# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Symbolic macros for OCI images containing OpenShell binaries."""

load("@bazel_skylib//rules:run_binary.bzl", "run_binary")
load("@bazel_skylib//rules:write_file.bzl", "write_file")
load("@rules_img//img:image.bzl", "image_index", "image_manifest")
load("@rules_img//img:layer.bzl", "file_metadata", "image_layer")
load("@rules_img//img:load.bzl", "image_load")

def _oci_binary_image_impl(
        name,
        visibility,
        base,
        binary,
        binary_path,
        cmd,
        entrypoint,
        env,
        exposed_ports,
        labels,
        mode,
        platforms,
        tag,
        user,
        working_dir):
    output = "{}_bin/{}".format(name, binary_path.split("/")[-1])
    internal_tags = ["manual"]

    config_fragment = None
    if exposed_ports:
        ports = {}
        for port in exposed_ports:
            ports[port] = {}
        config_fragment = name + "_config_fragment"
        write_file(
            name = config_fragment,
            out = config_fragment + ".json",
            content = [json.encode({
                "config": {
                    "ExposedPorts": ports,
                },
            })],
            tags = internal_tags,
        )
        config_fragment = ":" + config_fragment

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
        tags = internal_tags,
        tool = "@llvm//tools:llvm-strip",
    )

    image_layer(
        name = name + "_layer",
        srcs = {
            binary_path: ":" + name + "_stripped",
        },
        compress = "gzip",
        default_metadata = file_metadata(
            gid = 0,
            mode = mode,
            uid = 0,
        ),
        include_runfiles = False,
        tags = internal_tags,
    )

    manifests = []
    for platform, architecture in platforms.items():
        manifest = name + "_" + architecture
        image_manifest(
            name = manifest,
            base = base,
            cmd = cmd,
            config_fragment = config_fragment,
            entrypoint = entrypoint,
            env = env,
            labels = labels,
            layers = [":" + name + "_layer"],
            platform = platform,
            tags = internal_tags,
            user = user,
            working_dir = working_dir,
        )
        manifests.append(":" + manifest)

    image_index(
        name = name,
        annotations = labels,
        manifests = manifests,
        tags = internal_tags,
        visibility = visibility,
    )

    native.filegroup(
        name = name + "_oci_tarball",
        srcs = [":" + name],
        output_group = "oci_tarball",
        tags = internal_tags,
        visibility = visibility,
    )

    image_load(
        name = name + "_load",
        image = ":" + name,
        tag = tag,
        tags = internal_tags,
        visibility = visibility,
    )

oci_binary_image = macro(
    implementation = _oci_binary_image_impl,
    attrs = {
        "base": attr.label(
            mandatory = True,
            configurable = False,
            doc = "Base OCI image or platform-selecting image target.",
        ),
        "binary": attr.label(
            mandatory = True,
            configurable = False,
            doc = "Binary to strip and add to the image.",
        ),
        "binary_path": attr.string(
            mandatory = True,
            configurable = False,
            doc = "Absolute path of the binary in the image.",
        ),
        "cmd": attr.string_list(
            configurable = False,
            doc = "Default OCI command arguments.",
        ),
        "entrypoint": attr.string_list(
            mandatory = True,
            configurable = False,
            doc = "OCI image entrypoint.",
        ),
        "env": attr.string_dict(
            configurable = False,
            doc = "Default environment variables for the container.",
        ),
        "exposed_ports": attr.string_list(
            configurable = False,
            doc = "OCI exposed-port metadata, written as port/protocol entries.",
        ),
        "labels": attr.string_dict(
            configurable = False,
            doc = "OCI image labels and index annotations.",
        ),
        "mode": attr.string(
            default = "0755",
            configurable = False,
            doc = "Installed binary file mode.",
        ),
        "platforms": attr.label_keyed_string_dict(
            mandatory = True,
            configurable = False,
            doc = "Target platform labels mapped to OCI architecture names.",
        ),
        "tag": attr.string(
            mandatory = True,
            configurable = False,
            doc = "Local tag used by the generated load target.",
        ),
        "user": attr.string(
            configurable = False,
            doc = "OCI runtime user and group.",
        ),
        "working_dir": attr.string(
            configurable = False,
            doc = "OCI runtime working directory.",
        ),
    },
    doc = "Builds a multi-platform OCI image index around one binary.",
)
