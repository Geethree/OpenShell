# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Exposes release versions to Bazel build and packaging rules."""

def _release_version_repository_impl(rctx):
    cargo_version = rctx.os.environ.get("OPENSHELL_CARGO_VERSION", "") or "0.0.0"
    python_version = rctx.os.environ.get("OPENSHELL_PYTHON_VERSION", "") or cargo_version
    rpm_version = rctx.os.environ.get("OPENSHELL_RPM_VERSION", "") or "0.0.0"
    rpm_release = rctx.os.environ.get("OPENSHELL_RPM_RELEASE", "") or "1"
    rctx.file("BUILD.bazel", "exports_files([\"version.bzl\"])\n")
    rctx.file(
        "version.bzl",
        """OPENSHELL_CARGO_VERSION = {cargo}
OPENSHELL_PYTHON_VERSION = {python}
OPENSHELL_RPM_VERSION = {rpm_version}
OPENSHELL_RPM_RELEASE = {rpm_release}
""".format(
            cargo = json.encode(cargo_version),
            python = json.encode(python_version),
            rpm_release = json.encode(rpm_release),
            rpm_version = json.encode(rpm_version),
        ),
    )

_release_version_repository = repository_rule(
    implementation = _release_version_repository_impl,
    environ = [
        "OPENSHELL_CARGO_VERSION",
        "OPENSHELL_PYTHON_VERSION",
        "OPENSHELL_RPM_RELEASE",
        "OPENSHELL_RPM_VERSION",
    ],
)

def _release_version_impl(_module_ctx):
    _release_version_repository(name = "openshell_release_version")

release_version = module_extension(implementation = _release_version_impl)
