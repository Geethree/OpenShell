# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Exposes release versions to Bazel build and packaging rules."""

def _release_version_repository_impl(rctx):
    cargo_version = rctx.os.environ.get("OPENSHELL_CARGO_VERSION", "") or "0.0.0"
    python_version = rctx.os.environ.get("OPENSHELL_PYTHON_VERSION", "") or cargo_version
    rctx.file("BUILD.bazel", "exports_files([\"version.bzl\"])\n")
    rctx.file(
        "version.bzl",
        """OPENSHELL_CARGO_VERSION = {cargo}
OPENSHELL_PYTHON_VERSION = {python}
""".format(
            cargo = json.encode(cargo_version),
            python = json.encode(python_version),
        ),
    )

_release_version_repository = repository_rule(
    implementation = _release_version_repository_impl,
    environ = [
        "OPENSHELL_CARGO_VERSION",
        "OPENSHELL_PYTHON_VERSION",
    ],
)

def _release_version_impl(_module_ctx):
    _release_version_repository(name = "openshell_release_version")

release_version = module_extension(implementation = _release_version_impl)
