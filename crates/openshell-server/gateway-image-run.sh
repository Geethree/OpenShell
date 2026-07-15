#!/bin/bash

# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# --- begin runfiles.bash initialization v3 ---
# Copy-pasted from the Bazel Bash runfiles library v3.
set -uo pipefail; set +e; f=bazel_tools/tools/bash/runfiles/runfiles.bash
# shellcheck disable=SC1090
source "${RUNFILES_DIR:-/dev/null}/$f" 2>/dev/null || \
  source "$(grep -sm1 "^$f " "${RUNFILES_MANIFEST_FILE:-/dev/null}" | cut -f2- -d' ')" 2>/dev/null || \
  source "$0.runfiles/$f" 2>/dev/null || \
  source "$(grep -sm1 "^$f " "$0.runfiles_manifest" | cut -f2- -d' ')" 2>/dev/null || \
  source "$(grep -sm1 "^$f " "$0.exe.runfiles_manifest" | cut -f2- -d' ')" 2>/dev/null || \
  { echo>&2 "ERROR: cannot find $f"; exit 1; }; f=; set -e
# --- end runfiles.bash initialization v3 ---

gateway_loader=$(rlocation "$1")
supervisor_loader=$(rlocation "$2")
shift 2

if [[ -z "$gateway_loader" || -z "$supervisor_loader" ]]; then
  echo >&2 "ERROR: could not resolve the OCI image loaders from Bazel runfiles"
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo >&2 "ERROR: docker is not installed or is not on PATH"
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo >&2 "ERROR: the Docker daemon is not available"
  exit 1
fi

platform=${DOCKER_PLATFORM:-}
if [[ -z "$platform" ]]; then
  case "$(uname -m)" in
    arm64 | aarch64)
      platform=linux/arm64
      ;;
    x86_64 | amd64)
      platform=linux/amd64
      ;;
    *)
      echo >&2 "ERROR: unsupported host architecture: $(uname -m)"
      exit 1
      ;;
  esac
fi

case "$platform" in
  linux/arm64 | linux/amd64) ;;
  *)
    echo >&2 "ERROR: DOCKER_PLATFORM must be linux/arm64 or linux/amd64"
    exit 1
    ;;
esac

echo "Loading openshell/supervisor:dev for $platform"
"$supervisor_loader" --platform "$platform"

echo "Loading openshell/gateway:dev for $platform"
"$gateway_loader" --platform "$platform"

# An immutable local tag prevents the Docker driver from trying to refresh the
# development supervisor image from a registry before using it.
docker tag openshell/supervisor:dev openshell/supervisor:bazel

gateway_config=/tmp/openshell-gateway-bazel.toml
cat >"$gateway_config" <<'EOF'
[openshell]
version = 1

[openshell.gateway]
compute_drivers = ["docker"]
disable_tls = true

[openshell.drivers.docker]
supervisor_image = "openshell/supervisor:bazel"
EOF

docker_args=(run --rm)
if [[ -t 0 && -t 1 ]]; then
  docker_args+=(-it)
fi

exec docker "${docker_args[@]}" \
  --user 0 \
  -p 8080:8080 \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$gateway_config:/etc/openshell/gateway.toml:ro" \
  -e OPENSHELL_GATEWAY_CONFIG=/etc/openshell/gateway.toml \
  openshell/gateway:dev \
  --disable-tls \
  --drivers docker \
  --bind-address 0.0.0.0 \
  --port 8080 \
  "$@"
