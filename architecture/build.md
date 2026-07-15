# Build

This page records the stable build, CI, docs, and release architecture. It is
not a command reference. Contributor-facing workflow details live in
`CONTRIBUTING.md`, `CI.md`, and published docs.

## Artifacts

OpenShell builds these main artifacts:

| Artifact | Source |
|---|---|
| Gateway binary | `crates/openshell-server` |
| CLI package and Python SDK | `python/openshell` plus Rust binaries where packaged |
| Gateway container image | `deploy/docker/Dockerfile.gateway` |
| Supervisor container image | `deploy/docker/Dockerfile.supervisor` |
| Helm chart | `deploy/helm/openshell` |
| VM driver/runtime assets | `crates/openshell-driver-vm` |
| Published docs site | `docs/` rendered by Fern config in `fern/` |

Sandbox community images are built outside this repository.

## Build Features

Anonymous telemetry emission is gated behind a default-on `telemetry` Cargo
feature. It is defined in `openshell-core` (where the emission code, HTTP
client, and endpoint live) and forwarded by the binary crates that emit or
collect telemetry: `openshell-server` (gateway), `openshell-sandbox`
(supervisor), and `openshell-driver-vm`. Every crate depends on
`openshell-core` with `default-features = false`, so the binary crate's feature
is the single switch that enables `openshell-core/telemetry` for its build
graph. In-process drivers (`docker`, `kubernetes`, `podman`) inherit the
gateway's setting through feature unification and carry no passthrough.

Building a binary with `--no-default-features` compiles out telemetry entirely:
no endpoint, no telemetry HTTP client, and no emission code. With telemetry
compiled out, `telemetry::enabled()` is always `false` and the `emit_*` helpers
are no-ops, so the data-model types stay available and dependent crates compile
unchanged. The runtime `OPENSHELL_TELEMETRY_ENABLED` switch remains the way to
disable telemetry in a default (telemetry-enabled) build.

## Linux Runtime Environments

OpenShell uses different Linux libc environments for different host artifacts.
The standalone `openshell` CLI is built as a static musl binary so it can run on
a wide range of Linux distributions without depending on the host's glibc. Host
runtime binaries that use the GNU/Linux runtime environment are GNU-linked.
`openshell-gateway` and `openshell-driver-vm` are built with a glibc 2.28 floor.
The gateway bundles z3 into the release binary so Linux packages, standalone
tarballs, and gateway images do not depend on distro-specific z3 shared-library
SONAMEs.

## Bazel Cross-Build Graph

The Bazel graph is a hermetic cross-build path for the Rust binaries. It uses
`rules_rs` 0.0.96 for Rust and Cargo dependency resolution and `llvm` 0.8.11
(LLVM 22.1.8) for C, C++, linkers, sysroots, and ABI constraints. The Rust
toolchain stays aligned with `rust-toolchain.toml` rather than following the
ruleset's newest compiler independently.

The workspace defines these target platforms:

| Platform label | Rust target | Native ABI |
|---|---|---|
| `//bazel/platforms:linux_x86_64_musl` | `x86_64-unknown-linux-musl` | musl |
| `//bazel/platforms:linux_aarch64_musl` | `aarch64-unknown-linux-musl` | musl |
| `//bazel/platforms:linux_x86_64_gnu` | `x86_64-unknown-linux-gnu` | default glibc |
| `//bazel/platforms:linux_aarch64_gnu` | `aarch64-unknown-linux-gnu` | default glibc |
| `//bazel/platforms:linux_x86_64_gnu.2.28` | `x86_64-unknown-linux-gnu` | glibc 2.28 |
| `//bazel/platforms:linux_aarch64_gnu.2.28` | `aarch64-unknown-linux-gnu` | glibc 2.28 |
| `//bazel/platforms:macos_aarch64` | `aarch64-apple-darwin` | macOS arm64 |
| `//bazel/platforms:macos_x86_64` | `x86_64-apple-darwin` | macOS x86-64 |
| `//bazel/platforms:windows_aarch64_gnullvm` | `aarch64-pc-windows-gnullvm` | MinGW-w64/MSVCRT |
| `//bazel/platforms:windows_x86_64_gnullvm` | `x86_64-pc-windows-gnullvm` | MinGW-w64/MSVCRT |

The glibc 2.28 platforms share Rust's GNU target triples with the default-glibc
platforms. The distinct LLVM platform constraint selects the older sysroot and
enforces the ABI floor for native dependencies and the final link.

The platform definitions live together under `//bazel/platforms`. NVIDIA
developers can add `--config=rbe` to execute builds on the DCA build farm. The
RBE config defaults both the target and execution platform to Linux x86-64 GNU.
Callers can override the target with any platform in the matrix; actions still
execute on Linux x86-64 workers through the hermetic cross-toolchains.

Matrix validation follows the release component boundaries: CLI and supervisor
targets build on Linux musl and default GNU platforms, gateway and VM-driver
targets build on Linux GNU platforms, and CLI and gateway targets build for
both Darwin architectures. The VM driver builds for Apple Silicon macOS;
libkrun does not provide a macOS x86-64 backend. Windows cross-build validation
covers the CLI and Kubernetes driver on x86-64 and arm64 using Rust's GNU LLVM
ABI with hermetic MinGW-w64 headers and libraries. Unix-socket drivers, the
sandbox supervisors, gateway, VFIO, and VM driver are explicitly incompatible
with Windows. Support in the Bazel toolchain means a component can compile for
a platform; it does not by itself add a new published release artifact.
Cargo/Zig release workflows remain the publication source of truth.

Native dependencies stay inside the Bazel graph. Z3 is built from source with
a repository rule and a maintained native `cc_library` overlay, then reaches
Rust through Bazel `CcInfo`. The repository rule runs Z3's upstream source
generators and derives the exact static-library source closure; compilation uses
the hermetic LLVM toolchain without CMake or `rules_foreign_cc`. `z3-sys` bindgen
uses libclang built from the same LLVM source release. A cold build therefore
pays the one-time cost of compiling Z3 and libclang; Bazel's disk cache reuses
them across component builds.

The VM driver's Bazel target also owns its runtime inputs. `linux.bzl` builds
the pinned libkrunfw Linux kernel and applies the upstream libkrunfw patch set.
Native `rules_rs` targets build libkrun and its Linux libcap-ng dependency,
while `rules_go` builds pure-Go gvproxy and Linux guest umoci binaries from their
vendored source trees. Explicit target-platform transitions keep the kernel,
libkrun init, umoci, and `openshell-sandbox` on the Linux guest architecture
when the host target is macOS. Bazel compresses the five runtime inputs with a
Rust zstd action and passes them to the VM driver's build script as declared
inputs. This graph never downloads OpenShell release artifacts and does not use
`rules_foreign_cc`.

## Container Builds

The Bazel container graph uses `rules_img` to build a multi-platform OCI index
beside each packaged binary. Each index contains `linux/amd64` and
`linux/arm64` manifests. Build the self-contained OCI layout tarballs with:

```shell
bazel build \
  //crates/openshell-server:gateway_image_oci_tarball \
  //crates/openshell-sandbox:supervisor_image_oci_tarball \
  --config=rbe \
  --remote_download_outputs=toplevel
```

Load one architecture from either index into the locally available Docker,
Podman, or containerd daemon. For example, on Apple Silicon:

```shell
bazel run //crates/openshell-server:gateway_image_load -- --platform linux/arm64
bazel run //crates/openshell-sandbox:supervisor_image_load -- --platform linux/arm64
```

Use `linux/amd64` on an x86-64 host. The targets load
`openshell/gateway:dev` and `openshell/supervisor:dev`, matching the tags used
by the existing local gateway workflow.

The gateway runner loads both images for the local Docker daemon architecture,
writes an ephemeral Docker-driver configuration, and starts the gateway with
the Bazel-built supervisor image:

```shell
bazel run //crates/openshell-server:gateway_image_run --config=rbe
```

Set `DOCKER_PLATFORM=linux/amd64` or `DOCKER_PLATFORM=linux/arm64` to override
host architecture detection. Arguments after `--` are forwarded to the gateway.

The gateway manifests compile and strip `openshell-gateway` under the matching
glibc 2.28 target platform, then add it to a digest-pinned multi-platform
`gcr.io/distroless/cc-debian13:nonroot` base. The supervisor manifests compile
and strip the static musl `openshell-sandbox` binary. Their Alpine 3.22 roots are
assembled offline from the checked-in APK lock, including `nftables`, `iptables`,
and `iptables-legacy`. Image assembly and the locked APK root construction are
remote-execution eligible and reproducible.

The existing Docker image pipeline remains a two-step flow: build the Rust
binary natively for the target architecture, then assemble the container image
from the prebuilt binary. The gateway image is built from
`deploy/docker/Dockerfile.gateway` and the supervisor image from
`deploy/docker/Dockerfile.supervisor`. Neither Dockerfile compiles Rust — both
copy a staged binary out of `deploy/docker/.build/prebuilt-binaries/<arch>/`
into the final image.

Binary staging is driven by `tasks/scripts/stage-prebuilt-binaries.sh`. Gateway
binaries use `cargo zigbuild` with GNU targets pinned to glibc 2.28, including
native-architecture builds, so the gateway image, standalone tarballs, and Linux
packages share the same host portability floor. The gateway build enables
`bundled-z3`. Linux VM driver release artifacts use the same glibc floor so
package-managed VM support does not raise the package runtime requirement.
Gateway staging and release workflows set up the Zig C/C++ wrapper before
bundled Z3 builds and verify the maximum referenced `GLIBC_*` symbol version
before publishing or copying artifacts.
Supervisor binaries remain static musl and use `cargo zigbuild` when available,
including native CPU architectures, so C dependencies are compiled for the musl
target instead of the host GNU libc target. Local Docker image tasks infer the
target architecture from `DOCKER_PLATFORM` when set. Otherwise, they require
valid container engine host metadata and fail when the engine query is
unavailable or reports an unsupported architecture, avoiding host-kernel
fallbacks that can target the wrong architecture. CI invokes the same staging
step via the `rust-native-build.yml` workflow (per-architecture, per-component)
and uploads the result as an artifact that the image build job downloads back
into the staging directory before running Buildx.

Runtime layout:

- **Gateway**: `gcr.io/distroless/cc-debian13:nonroot` base, GNU-linked binary at
  `/usr/local/bin/openshell-gateway`, runs as UID/GID `1000:1000`. Linux GNU
  gateway binaries must not reference `GLIBC_*` symbols newer than
  `GLIBC_2.28`; release workflows verify this before publishing artifacts. The
  gateway bundles z3, so the image does not need a distro-provided z3 runtime.
- **VM driver**: host GNU-linked binary installed at
  `/usr/libexec/openshell/openshell-driver-vm` in Linux packages and published
  as a release artifact. Linux GNU VM driver binaries must not reference
  `GLIBC_*` symbols newer than `GLIBC_2.28`; release workflows verify this
  before publishing artifacts.
- **Supervisor**: Alpine base with `nftables`, static musl binary at
  `/openshell-sandbox`. Static linkage keeps the binary usable when the image
  is mounted/extracted into sandbox environments (Docker extraction, Podman
  image volumes, Kubernetes init-container copy-self), while `nftables` supports
  Kubernetes supervisor sidecar egress enforcement.

Gateway image builds bake the corresponding supervisor image tag into the
gateway binary so Docker sandboxes do not depend on `:latest` by default.
The Helm chart omits the supervisor image from gateway configuration unless an
operator supplies a repository or tag override, preserving that build-time
pairing for Kubernetes sandboxes as well.
Package formulas also pin Docker supervisor extraction to the matching release
image tag so standalone gateway binaries do not infer image tags from package
versions.
The Homebrew service keeps gateway TLS under the Homebrew state directory but
mirrors Docker sandbox client TLS into `$HOME/.local/state/openshell/homebrew/tls`
at service start, because Docker Desktop bind mounts must use paths visible to
the macOS user's shared home directory.

Local image work should use `mise` tasks rather than direct Docker commands so
the same staging and tagging assumptions are used locally and in CI.

Container-engine selection is centralized in `tasks/scripts/container-engine.sh`.
`CONTAINER_ENGINE=docker|podman` is the only explicit override. Docker- and
Podman-backed e2e wrappers validate that override against their lane, set
`OPENSHELL_E2E_DRIVER`, and reject the removed
`OPENSHELL_E2E_CONTAINER_ENGINE` selector so build helpers and Rust e2e support
containers use the same engine. When no explicit override is present, an e2e
driver requirement wins, then a local-cluster requirement, then host
auto-detection.

Local Kubernetes image workflows opt into cluster-aware selection with
`CONTAINER_ENGINE_TARGET=local-k8s-cluster`. The hint is intentionally scoped to
Skaffold-style `push: false` builds where the image must land in the engine
backing the active local cluster: `k3d-*` contexts require Docker, `kind-*`
contexts use `KIND_EXPERIMENTAL_PROVIDER=docker|podman` when set, and ambiguous
or unknown contexts require an explicit `CONTAINER_ENGINE`. Other image builds
do not infer from kube context.

## Python Wheel Packaging

The generated protobuf/gRPC stubs under `python/openshell/_proto/` are gitignored
build outputs. Maturin honors `.gitignore` when collecting `python-source`
files, so native builds and `pip install .` need the `[tool.maturin].include`
globs in `pyproject.toml`. Bazel declares the generated modules as wheel inputs
directly and does not depend on source-tree generation.

The Bazel graph uses `rules_python` with a hermetic Python 3.13 toolchain and
uv-generated dependency locks for Linux and macOS on x86-64 and arm64. It does
not use Gazelle or wheel modifications. A Bazel Skylib `run_binary` action
generates the protobuf and gRPC modules as declared outputs and rewrites their
local imports to be package relative. Bazel exposes the SDK as
`//python:openshell`. The existing pytest suite runs as `//python:tests`; neither
target depends on stubs generated into the source tree by `mise`.

`//python:wheels_manylinux` cross-builds both Linux wheels with the hermetic
glibc 2.28 platforms. The outputs use the `py3-none-manylinux_2_28_x86_64` and
`py3-none-manylinux_2_28_aarch64` tags and include the stripped Bazel-built CLI
under the wheel's `scripts` data directory. Callers provide the embedded
binary's SemVer through `OPENSHELL_CARGO_VERSION` and the wheel's PEP 440
version through `OPENSHELL_PYTHON_VERSION`. The existing release workflows are
unchanged; the macOS arm64 wheel remains on the Maturin/osxcross packaging
path.

## RPM Packaging

`//crates/openshell-cli:rpms` produces `openshell` and `openshell-gateway` RPMs
for x86-64 and arm64. The base package declaration lives beside the CLI binary
and contains the stripped, musl-linked CLI. The gateway subpackage declaration
lives beside the gateway binary and contains the stripped glibc 2.28 gateway,
its user systemd unit, default configuration, and gateway documentation. The
Python SDK remains a separately published wheel.

```shell
bazel build //crates/openshell-cli:rpms \
  --config=rbe \
  --remote_download_outputs=toplevel
```

`rules_pkg` creates the RPM metadata and payload. Its `rpmbuild` execution
toolchain is a checksum-pinned AlmaLinux 9.7 RPM tree resolved by `bazeldnf`, so
remote workers do not need RPM tooling installed. `OPENSHELL_CARGO_VERSION`
sets the Rust package version; `OPENSHELL_RPM_VERSION` and
`OPENSHELL_RPM_RELEASE` set the RPM version and release.

## CI and E2E

Required checks run on GitHub Actions. Workflows that use NVIDIA self-hosted runners trigger from copy-pr-bot mirror branches, so trusted PRs are mirrored into `pull-request/<N>` branches before those workflows run.

The high-level CI model:

1. PR-context gate jobs publish required statuses for the PR head commit.
2. Standard branch checks run from trusted mirror branches.
3. Label-gated E2E, GPU, and Kubernetes checks run from trusted mirror branches.
4. Gate jobs verify that the mirror branch matches the PR head and that the expected non-gate workflow actually ran.
5. Release workflows rebuild and publish binaries, wheels, images, and docs.

See `CI.md` for the contributor workflow and labels.

## Docs Site

Published docs live in `docs/`. Navigation lives in `docs/index.yml`. Fern site
configuration, components, theme assets, and publish settings live in `fern/`.

Use `mise run docs` for strict validation and `mise run docs:serve` for local
preview. PR previews are produced by `.github/workflows/branch-docs.yml` when
Fern credentials are available. Production docs publish from the release tag
workflow.

## Validation Expectations

- Run `mise run pre-commit` before committing.
- Run `mise run test` after code changes.
- Run `mise run e2e` for sandbox, policy, driver, or deployment changes when the
  affected runtime can be exercised.
- Run `mise run ci` before opening a PR when practical.
- Run `mise run docs` when `docs/` or `fern/` changes.

Architecture-only changes should still check links and references because this
directory is used by agents during implementation and review.
