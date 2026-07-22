#!/usr/bin/env bash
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

with_docker_gateway=$(rlocation "$1")
gateway_loader=$(rlocation "$2")
supervisor_loader=$(rlocation "$3")

if [[ -z "$with_docker_gateway" \
   || -z "$gateway_loader" \
   || -z "$supervisor_loader" ]]; then
  echo >&2 "ERROR: could not resolve the Docker gateway test inputs from Bazel runfiles"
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

supervisor_image=openshell/supervisor:bazel-e2e
docker tag openshell/supervisor:dev "$supervisor_image"

gateway_config="/tmp/openshell-gateway-bazel-e2e-$$.toml"
container_name="openshell-bazel-e2e-$$"
container_started=0

cat >"$gateway_config" <<EOF
[openshell]
version = 1

[openshell.gateway]
compute_drivers = ["docker"]
disable_tls = true

[openshell.drivers.docker]
supervisor_image = "$supervisor_image"
EOF

cleanup() {
  local status=$?
  trap - EXIT

  if [[ "$status" -ne 0 && "$container_started" -eq 1 ]]; then
    echo "=== Bazel Docker gateway log ===" >&2
    docker logs "$container_name" >&2 2>&1 || true
    echo "=== end Bazel Docker gateway log ===" >&2
  fi

  if [[ "$container_started" -eq 1 ]]; then
    docker rm -f "$container_name" >/dev/null 2>&1 || true
  fi
  rm -f "$gateway_config"

  exit "$status"
}
trap cleanup EXIT

docker create \
  --name "$container_name" \
  --user 0 \
  --publish 8080 \
  --publish 8081 \
  --volume /var/run/docker.sock:/var/run/docker.sock \
  --env OPENSHELL_GATEWAY_CONFIG=/tmp/openshell-gateway.toml \
  openshell/gateway:dev \
  --disable-tls \
  --drivers docker \
  --bind-address 0.0.0.0 \
  --port 8080 \
  --health-port 8081 >/dev/null
container_started=1

# The RBE action and its sibling Docker daemon do not share a mount namespace,
# so a bind mount of a test-created file appears as a directory to the daemon.
# docker cp streams the configuration through the Docker socket instead.
docker cp "$gateway_config" "$container_name:/tmp/openshell-gateway.toml"
docker start "$container_name" >/dev/null

port_mapping=$(docker port "$container_name" 8080/tcp | head -n 1)
host_port=${port_mapping##*:}
if [[ -z "$host_port" || "$host_port" == "$port_mapping" ]]; then
  echo >&2 "ERROR: could not determine the Docker gateway host port"
  exit 1
fi

health_port_mapping=$(docker port "$container_name" 8081/tcp | head -n 1)
health_host_port=${health_port_mapping##*:}
if [[ -z "$health_host_port" || "$health_host_port" == "$health_port_mapping" ]]; then
  echo >&2 "ERROR: could not determine the Docker gateway health host port"
  exit 1
fi

export OPENSHELL_GATEWAY_ENDPOINT="http://127.0.0.1:${host_port}"
export OPENSHELL_E2E_HEALTH_ENDPOINT="http://127.0.0.1:${health_host_port}"

# Expanded by the inner Bash process after with-docker-gateway.sh registers
# the temporary endpoint configuration.
# shellcheck disable=SC2016
"$with_docker_gateway" bash -c '
  for _ in $(seq 1 60); do
    if curl --fail --silent --show-error "$OPENSHELL_E2E_HEALTH_ENDPOINT/readyz" >/dev/null; then
      exit 0
    fi
    sleep 2
  done
  exit 1
'
