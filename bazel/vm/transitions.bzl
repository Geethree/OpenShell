# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Small target-platform transitions used by the VM runtime graph."""

load("@bazel_skylib//rules:run_binary.bzl", "run_binary")

def _platform_transition_impl(_settings, attr):
    return {"//command_line_option:platforms": str(attr.platform)}

_platform_transition = transition(
    implementation = _platform_transition_impl,
    inputs = [],
    outputs = ["//command_line_option:platforms"],
)

def _go_platform_transition_impl(_settings, attr):
    return {
        "//command_line_option:platforms": str(attr.platform),
        "@rules_go//go/config:pure": True,
    }

_go_platform_transition = transition(
    implementation = _go_platform_transition_impl,
    inputs = [],
    outputs = [
        "//command_line_option:platforms",
        "@rules_go//go/config:pure",
    ],
)

def _pure_go_transition_impl(_settings, _attr):
    return {"@rules_go//go/config:pure": True}

_pure_go_transition = transition(
    implementation = _pure_go_transition_impl,
    inputs = [],
    outputs = ["@rules_go//go/config:pure"],
)

def _platform_file_impl(ctx):
    if len(ctx.attr.src) != 1:
        fail("platform_file transition produced {} configurations".format(len(ctx.attr.src)))
    default = ctx.attr.src[0][DefaultInfo]
    files = default.files
    if len(files.to_list()) != 1:
        fail("platform_file src must produce exactly one file, got {}".format(files.to_list()))
    return DefaultInfo(
        files = files,
        runfiles = default.default_runfiles,
    )

platform_file = rule(
    implementation = _platform_file_impl,
    attrs = {
        "src": attr.label(
            cfg = _platform_transition,
            mandatory = True,
        ),
        "platform": attr.label(mandatory = True),
        "_allowlist_function_transition": attr.label(
            default = "@bazel_tools//tools/allowlists/function_transition_allowlist",
        ),
    },
    doc = "Forwards one file built for an explicit target platform.",
)

go_platform_file = rule(
    implementation = _platform_file_impl,
    attrs = {
        "src": attr.label(
            cfg = _go_platform_transition,
            mandatory = True,
        ),
        "platform": attr.label(mandatory = True),
        "_allowlist_function_transition": attr.label(
            default = "@bazel_tools//tools/allowlists/function_transition_allowlist",
        ),
    },
    doc = "Forwards one pure-Go file built for an explicit target platform.",
)

pure_go_file = rule(
    implementation = _platform_file_impl,
    attrs = {
        "src": attr.label(
            cfg = _pure_go_transition,
            mandatory = True,
        ),
        "_allowlist_function_transition": attr.label(
            default = "@bazel_tools//tools/allowlists/function_transition_allowlist",
        ),
    },
    doc = "Forwards one pure-Go file without changing its target platform.",
)

def vm_target_compatibility():
    """Returns the compatibility constraint shared by VM build targets."""
    return select({
        "//bazel/vm:macos_x86_64": ["@platforms//:incompatible"],
        "//bazel/vm:musl": ["@platforms//:incompatible"],
        "@platforms//os:windows": ["@platforms//:incompatible"],
        "//conditions:default": [],
    })

def zstd_compress(name, src, out, target_compatible_with = []):
    """Compresses one declared target with the repository's Rust zstd tool."""
    run_binary(
        name = name,
        srcs = [src],
        outs = [out],
        args = [
            "$(execpath {})".format(src),
            "$(execpath {})".format(out),
        ],
        target_compatible_with = target_compatible_with,
        tool = "//bazel/vm:zstd_compress",
    )
