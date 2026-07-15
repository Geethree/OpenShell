# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Symbolic macros for building OpenShell RPM packages."""

load("@bazel_lib//lib:copy_to_directory.bzl", "copy_to_directory")
load("@bazel_skylib//rules:run_binary.bzl", "run_binary")
load("@rules_pkg//pkg:mappings.bzl", "pkg_attributes", "pkg_files")
load("@rules_pkg//pkg:rpm_pfg.bzl", "pkg_rpm", "pkg_sub_rpm")
load("//bazel/platforms:transitions.bzl", "platform_file", "platform_files")

_MANUAL_TAGS = ["manual"]

def _cpu_constraint(architecture):
    if architecture == "aarch64":
        return "@platforms//cpu:aarch64"
    if architecture == "x86_64":
        return "@platforms//cpu:x86_64"
    fail("unsupported RPM architecture: {}".format(architecture))

def _split_destination(destination):
    parts = destination.split("/")
    if len(parts) < 2 or not parts[-1]:
        fail("RPM destination must be an absolute file path: {}".format(destination))
    return "/".join(parts[:-1]), parts[-1]

def _declare_binary_files(name, binary, destination, platforms):
    install_dir, binary_name = _split_destination(destination)
    output = "{}_bin/{}".format(name, binary_name)
    run_binary(
        name = name + "_stripped",
        srcs = [binary],
        outs = [output],
        args = [
            "--strip-all",
            "-o",
            "$(execpath {})".format(output),
            "$(execpath {})".format(binary),
        ],
        tags = _MANUAL_TAGS,
        tool = "@llvm//tools:llvm-strip",
    )

    configured_binaries = {}
    for platform, architecture in platforms.items():
        config = name + "_" + architecture + "_config"
        configured_binary = name + "_" + architecture
        native.config_setting(
            name = config,
            constraint_values = [_cpu_constraint(architecture)],
        )
        platform_file(
            name = configured_binary,
            src = ":" + name + "_stripped",
            platform = platform,
            tags = _MANUAL_TAGS,
        )
        configured_binaries[":" + config] = ":" + configured_binary

    selected_binary = name + "_selected"
    native.alias(
        name = selected_binary,
        actual = select(configured_binaries),
        tags = _MANUAL_TAGS,
    )

    files = name + "_files"
    pkg_files(
        name = files,
        srcs = [":" + selected_binary],
        attributes = pkg_attributes(
            group = "root",
            mode = "0755",
            user = "root",
        ),
        prefix = install_dir,
        renames = {
            ":" + selected_binary: binary_name,
        },
    )
    return ":" + files

def _declare_data_files(name, files):
    targets = []
    for index, (src, destination) in enumerate(files.items()):
        install_dir, filename = _split_destination(destination)
        target = "{}_data_{}".format(name, index)
        pkg_files(
            name = target,
            srcs = [src],
            attributes = pkg_attributes(
                group = "root",
                mode = "0644",
                user = "root",
            ),
            prefix = install_dir,
            renames = {
                src: filename,
            },
        )
        targets.append(":" + target)
    return targets

def _rpm_subpackage_impl(
        name,
        visibility,
        binary,
        binary_destination,
        binary_platforms,
        description,
        files,
        package_name,
        requires,
        summary):
    srcs = [
        _declare_binary_files(
            name = name + "_binary",
            binary = binary,
            destination = binary_destination,
            platforms = binary_platforms,
        ),
    ] + _declare_data_files(name, files)

    pkg_sub_rpm(
        name = name,
        package_name = package_name,
        srcs = srcs,
        description = description,
        requires = requires,
        summary = summary,
        visibility = visibility,
    )

rpm_subpackage = macro(
    implementation = _rpm_subpackage_impl,
    attrs = {
        "binary": attr.label(
            mandatory = True,
            configurable = False,
            doc = "Binary included in the subpackage.",
        ),
        "binary_destination": attr.string(
            mandatory = True,
            configurable = False,
            doc = "Absolute installed path of the binary.",
        ),
        "binary_platforms": attr.label_keyed_string_dict(
            mandatory = True,
            configurable = False,
            doc = "Target platform labels mapped to RPM architecture names.",
        ),
        "description": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "files": attr.label_keyed_string_dict(
            configurable = False,
            doc = "Source labels mapped to absolute installed paths.",
        ),
        "package_name": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "requires": attr.string_list(
            configurable = False,
        ),
        "summary": attr.string(
            mandatory = True,
            configurable = False,
        ),
    },
    doc = "Builds a component-owned RPM subpackage around one binary.",
)

def _rpm_package_impl(
        name,
        visibility,
        binary,
        binary_destination,
        binary_platforms,
        description,
        files,
        license,
        out,
        package_name,
        platforms,
        release,
        root_path,
        subrpms,
        summary,
        url,
        version):
    srcs = [
        _declare_binary_files(
            name = name + "_binary",
            binary = binary,
            destination = binary_destination,
            platforms = binary_platforms,
        ),
    ] + _declare_data_files(name, files)

    architecture_select = {}
    filename_select = {}
    configured_rpms = []
    for platform, architecture in platforms.items():
        config = name + "_" + architecture + "_config"
        configured_rpm = name + "_" + architecture
        native.config_setting(
            name = config,
            constraint_values = [_cpu_constraint(architecture)],
        )
        architecture_select[":" + config] = architecture
        filename_select[":" + config] = "{}-{}-{}.{}.rpm".format(
            package_name,
            version,
            release,
            architecture,
        )
        platform_files(
            name = configured_rpm,
            src = ":" + name + "_package",
            platform = platform,
            tags = _MANUAL_TAGS,
        )
        configured_rpms.append(":" + configured_rpm)

    pkg_rpm(
        name = name + "_package",
        package_name = package_name,
        srcs = srcs,
        architecture = select(architecture_select),
        binary_payload_compression = "w9.gzdio",
        description = description,
        exec_compatible_with = [
            "@platforms//cpu:x86_64",
            "@platforms//os:linux",
        ],
        license = license,
        package_file_name = select(filename_select),
        release = release,
        source_date_epoch = 0,
        subrpms = subrpms,
        summary = summary,
        tags = _MANUAL_TAGS,
        url = url,
        version = version,
    )

    copy_to_directory(
        name = name,
        srcs = configured_rpms,
        out = out,
        root_paths = [root_path],
        tags = _MANUAL_TAGS,
        visibility = visibility,
    )

rpm_package = macro(
    implementation = _rpm_package_impl,
    attrs = {
        "binary": attr.label(
            mandatory = True,
            configurable = False,
            doc = "Binary included in the base package.",
        ),
        "binary_destination": attr.string(
            mandatory = True,
            configurable = False,
            doc = "Absolute installed path of the binary.",
        ),
        "binary_platforms": attr.label_keyed_string_dict(
            mandatory = True,
            configurable = False,
            doc = "Binary target platforms mapped to RPM architecture names.",
        ),
        "description": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "files": attr.label_keyed_string_dict(
            configurable = False,
            doc = "Source labels mapped to absolute installed paths.",
        ),
        "license": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "out": attr.string(
            default = "rpms",
            configurable = False,
        ),
        "package_name": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "platforms": attr.label_keyed_string_dict(
            mandatory = True,
            configurable = False,
            doc = "Package target platforms mapped to RPM architecture names.",
        ),
        "release": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "root_path": attr.string(
            mandatory = True,
            configurable = False,
            doc = "Input root removed from the collected RPM output paths.",
        ),
        "subrpms": attr.label_list(
            configurable = False,
        ),
        "summary": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "url": attr.string(
            mandatory = True,
            configurable = False,
        ),
        "version": attr.string(
            mandatory = True,
            configurable = False,
        ),
    },
    doc = "Builds and collects a multi-architecture RPM around one binary.",
)
