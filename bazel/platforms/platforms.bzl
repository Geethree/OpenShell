# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Target platforms for the OpenShell release build matrix."""

PLATFORMS = {
    "linux_x86_64_musl": {
        "constraint_values": [
            "@llvm//constraints/pie:off",
            "@rules_rs//rs/platforms/constraints:musl",
        ],
        "parent": "@llvm//platforms:linux_x86_64_musl",
    },
    "linux_aarch64_musl": {
        "constraint_values": [
            "@llvm//constraints/pie:off",
            "@rules_rs//rs/platforms/constraints:musl",
        ],
        "parent": "@llvm//platforms:linux_aarch64_musl",
    },
    "linux_x86_64_gnu": {
        "exec_properties": {
            "Arch": "amd64",
            "OSFamily": "Linux",
        },
        "parent": "@llvm//platforms:linux_x86_64",
    },
    "linux_aarch64_gnu": {
        "parent": "@llvm//platforms:linux_aarch64",
    },
    "linux_x86_64_gnu.2.28": {
        "parent": "@llvm//platforms:linux_x86_64_gnu.2.28",
    },
    "linux_aarch64_gnu.2.28": {
        "parent": "@llvm//platforms:linux_aarch64_gnu.2.28",
    },
    "macos_aarch64": {
        "parent": "@llvm//platforms:macos_aarch64",
    },
    "macos_x86_64": {
        "parent": "@llvm//platforms:macos_x86_64",
    },
    "windows_aarch64_gnullvm": {
        "constraint_values": [
            "@llvm//constraints/windows/abi:gnullvm",
            "@llvm//constraints/windows/crt:msvcrt",
        ],
        "parent": "@llvm//platforms:windows_aarch64",
    },
    "windows_x86_64_gnullvm": {
        "constraint_values": [
            "@llvm//constraints/windows/abi:gnullvm",
            "@llvm//constraints/windows/crt:msvcrt",
        ],
        "parent": "@llvm//platforms:windows_x86_64",
    },
}

def register_platforms():
    """Registers all supported OpenShell target platforms."""
    for name, config in PLATFORMS.items():
        native.platform(
            name = name,
            constraint_values = config.get("constraint_values", []),
            exec_properties = config.get("exec_properties", {}),
            parents = [config["parent"]],
            visibility = ["//visibility:public"],
        )
