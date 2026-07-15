# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Reusable target-platform transitions for release artifacts."""

def _platform_transition_impl(_settings, attr):
    return {"//command_line_option:platforms": str(attr.platform)}

_platform_transition = transition(
    implementation = _platform_transition_impl,
    inputs = [],
    outputs = ["//command_line_option:platforms"],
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

def _platform_files_impl(ctx):
    if len(ctx.attr.src) != 1:
        fail("platform_files transition produced {} configurations".format(len(ctx.attr.src)))
    default = ctx.attr.src[0][DefaultInfo]
    return DefaultInfo(
        files = default.files,
        runfiles = default.default_runfiles,
    )

platform_files = rule(
    implementation = _platform_files_impl,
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
    doc = "Forwards files built for an explicit target platform.",
)
