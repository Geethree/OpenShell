# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Repository rules for source-built VM runtime dependencies."""

_LIBKRUN_PACKAGES = [
    "arch",
    "arch_gen",
    "aws_nitro",
    "cpuid",
    "devices",
    "hvf",
    "kernel",
    "krun_display",
    "krun_input",
    "polly",
    "rutabaga_gfx",
    "smbios",
    "utils",
    "vmm",
]

def _libkrun_repository_impl(rctx):
    rctx.download_and_extract(
        url = rctx.attr.urls,
        integrity = rctx.attr.integrity,
        stripPrefix = rctx.attr.strip_prefix,
    )

    # capng is only referenced by Linux virtio-fs code. Keeping it in the
    # unconditional dependency set makes Darwin builds try to link libcap-ng.
    devices_toml_path = rctx.path("src/devices/Cargo.toml")
    devices_toml = rctx.read(devices_toml_path)
    capng_dep = 'capng = "0.2.3"\n'
    if capng_dep not in devices_toml:
        fail("libkrun devices Cargo.toml no longer has the expected capng dependency")
    devices_toml = devices_toml.replace(capng_dep, "")
    linux_deps = '[target.\'cfg(target_os = "linux")\'.dependencies]\n'
    if linux_deps not in devices_toml:
        fail("libkrun devices Cargo.toml no longer has Linux target dependencies")
    devices_toml = devices_toml.replace(linux_deps, linux_deps + capng_dep)
    rctx.file("src/devices/Cargo.toml", devices_toml)

    for path in [
        "src/devices/src/virtio/fs/linux/passthrough.rs",
        "src/devices/src/virtio/fs/macos/passthrough.rs",
    ]:
        content = rctx.read(path)
        old = 'include_bytes!("../../../../../../init/init")'
        if old not in content:
            fail("{} no longer embeds the expected init path".format(path))
        rctx.file(path, content.replace(old, 'include_bytes!(env!("LIBKRUN_INIT_PATH"))'))

    vmm_builder = "src/vmm/src/builder.rs"
    content = rctx.read(vmm_builder)
    old = 'include_bytes!("../../../edk2/KRUN_EFI.silent.fd")'
    if old not in content:
        fail("{} no longer embeds the expected EDK2 path".format(vmm_builder))
    rctx.file(vmm_builder, content.replace(old, 'include_bytes!(env!("LIBKRUN_EDK2_PATH"))'))

    rctx.file(
        "BUILD.bazel",
        """load("@@//bazel/platforms:transitions.bzl", "platform_file")

package(default_visibility = ["//visibility:public"])

exports_files([
    "Cargo.lock",
    "Cargo.toml",
    "edk2/KRUN_EFI.silent.fd",
])

platform_file(
    name = "init_linux_x86_64",
    src = "//init:init",
    platform = "@llvm//platforms:linux_x86_64_musl",
)

platform_file(
    name = "init_linux_aarch64",
    src = "//init:init",
    platform = "@llvm//platforms:linux_aarch64_musl",
)

alias(
    name = "init_guest",
    actual = select({
        "@platforms//cpu:x86_64": ":init_linux_x86_64",
        "@platforms//cpu:aarch64": ":init_linux_aarch64",
    }),
)

alias(
    name = "libkrun",
    actual = "//src/libkrun:libkrun",
)
""",
    )

    rctx.file(
        "init/BUILD.bazel",
        """load("@rules_cc//cc:cc_binary.bzl", "cc_binary")

package(default_visibility = ["//visibility:public"])

cc_binary(
    name = "init",
    srcs = [
        "init.c",
        "jsmn.h",
    ],
    features = [
        "-static_link_cpp_runtimes",
        "fully_static_link",
    ],
    linkopts = ["-static"],
    linkstatic = True,
    target_compatible_with = ["@platforms//os:linux"],
)
""",
    )

    for package in _LIBKRUN_PACKAGES:
        extra = ""
        if package == "devices":
            extra = ',\n    compile_data = ["//:init_guest"],\n    rustc_env = {"LIBKRUN_INIT_PATH": "$(execpath //:init_guest)"}'
        elif package == "vmm":
            extra = ',\n    compile_data = ["//:edk2/KRUN_EFI.silent.fd"],\n    rustc_env = {"LIBKRUN_EDK2_PATH": "$(execpath //:edk2/KRUN_EFI.silent.fd)"}'
        rctx.file(
            "src/{}/BUILD.bazel".format(package),
            """load("@@//third_party/vm:libkrun_rules.bzl", "libkrun_rust_library")

package(default_visibility = ["//visibility:public"])

libkrun_rust_library(
    name = "{package}"{extra},
)
""".format(package = package, extra = extra),
        )

    rctx.file(
        "src/libkrun/BUILD.bazel",
        """load("@@//third_party/vm:libkrun_rules.bzl", "libkrun_rust_shared_library")

package(default_visibility = ["//visibility:public"])

libkrun_rust_shared_library(
    name = "libkrun",
    crate_name = "krun",
)
""",
    )

libkrun_repository = repository_rule(
    implementation = _libkrun_repository_impl,
    attrs = {
        "integrity": attr.string(mandatory = True),
        "strip_prefix": attr.string(mandatory = True),
        "urls": attr.string_list(mandatory = True),
    },
)

def _parse_kconfig(content):
    values = {}
    for raw_line in content.splitlines():
        line = raw_line.strip()
        if line.startswith("CONFIG_") and "=" in line:
            key, value = line.split("=", 1)
            values[key] = value
        elif line.startswith("# CONFIG_") and line.endswith(" is not set"):
            key = line[len("# "):-len(" is not set")]
            values[key] = None
    return values

def _merged_kconfig_repository_impl(rctx):
    values = _parse_kconfig(rctx.read(rctx.attr.base))
    values.update(_parse_kconfig(rctx.read(rctx.attr.overlay)))

    lines = []
    for key in sorted(values.keys()):
        value = values[key]
        if value == None:
            lines.append("# {} is not set".format(key))
        else:
            lines.append("{}={}".format(key, value))

    rctx.file("config", "\n".join(lines) + "\n")
    rctx.file(
        "BUILD.bazel",
        """package(default_visibility = ["//visibility:public"])

exports_files(["config"])
""",
    )

merged_kconfig_repository = repository_rule(
    implementation = _merged_kconfig_repository_impl,
    attrs = {
        "base": attr.label(allow_single_file = True, mandatory = True),
        "overlay": attr.label(allow_single_file = True, mandatory = True),
    },
)
