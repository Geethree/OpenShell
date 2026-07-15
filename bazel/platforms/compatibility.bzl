# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Shared target compatibility helpers for OpenShell platforms."""

def windows_target_compatibility():
    """Marks targets with Unix-only implementations as incompatible on Windows."""
    return select({
        "@platforms//os:windows": ["@platforms//:incompatible"],
        "//conditions:default": [],
    })
