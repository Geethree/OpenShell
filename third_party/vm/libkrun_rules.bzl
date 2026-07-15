# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Native rules_rs wrappers for the libkrun Cargo workspace."""

load("@libkrun_crates//:data.bzl", "DEP_DATA")
load("@libkrun_crates//:defs.bzl", "RESOLVED_PLATFORMS", "aliases", "all_crate_deps")
load("@rules_rs//rs:rust_library.bzl", "rust_library")
load("@rules_rs//rs:rust_shared_library.bzl", "rust_shared_library")

def _crate_features(package):
    data = DEP_DATA[package]
    conditional = data["crate_features_by_platform"]
    if not conditional:
        return data["crate_features"]
    return data["crate_features"] + select(conditional | {"//conditions:default": []})

def libkrun_rust_library(name, compile_data = [], rustc_env = {}):
    package = native.package_name()
    rust_library(
        name = name,
        aliases = aliases(package_name = package),
        compile_data = compile_data,
        crate_features = _crate_features(package),
        crate_name = name,
        crate_root = "src/lib.rs",
        deps = all_crate_deps(
            normal = True,
            package_name = package,
        ),
        edition = "2021",
        rustc_env = rustc_env,
        srcs = native.glob(["src/**/*.rs"]),
        target_compatible_with = RESOLVED_PLATFORMS,
    )

def libkrun_rust_shared_library(name, crate_name):
    package = native.package_name()
    rust_shared_library(
        name = name,
        aliases = aliases(package_name = package),
        crate_features = _crate_features(package),
        crate_name = crate_name,
        crate_root = "src/lib.rs",
        deps = all_crate_deps(
            normal = True,
            package_name = package,
        ),
        edition = "2021",
        rustc_flags = select({
            "@platforms//os:linux": [
                "-Clink-arg=-Wl,-soname,libkrun.so.1",
            ],
            "@platforms//os:macos": [
                "-Clink-arg=-Wl,-install_name,libkrun.1.dylib,-compatibility_version,1.0.0,-current_version,1.17.4",
                "-lframework=Hypervisor",
            ],
        }),
        srcs = native.glob(["src/**/*.rs"]),
        target_compatible_with = RESOLVED_PLATFORMS,
    )
