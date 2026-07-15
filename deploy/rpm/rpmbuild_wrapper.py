# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Run the checksum-pinned AlmaLinux rpmbuild toolchain from Bazel runfiles."""

import os
import sys
import tarfile
import tempfile
from pathlib import Path

from python.runfiles import runfiles


def _runfile(path: str) -> Path:
    runfiles_tree = runfiles.Create()
    if runfiles_tree is None:
        raise RuntimeError("Bazel runfiles are unavailable")

    resolved = runfiles_tree.Rlocation(f"_main/{path}")
    if resolved is None:
        raise RuntimeError(f"Bazel runfile not found: {path}")
    return Path(resolved)


def _target_arguments(arguments: list[str], temp_dir: Path) -> list[str]:
    candidates: list[tuple[int, str, Path]] = []
    for index, argument in enumerate(arguments):
        if argument.startswith("build_rpm_options "):
            candidates.append(
                (index, "build_rpm_options ", Path(argument.partition(" ")[2]))
            )
        elif argument.endswith(".spec"):
            candidates.append((index, "", Path(argument)))

    for index, prefix, candidate in candidates:
        if not candidate.is_file():
            continue
        lines = candidate.read_text().splitlines()
        for line in lines:
            if line.startswith("BuildArch:"):
                architecture = line.partition(":")[2].strip()
                if architecture != "noarch":
                    patched = temp_dir / candidate.name
                    patched.write_text(
                        "\n".join(
                            item for item in lines if not item.startswith("BuildArch:")
                        )
                        + "\n"
                    )
                    arguments[index] = f"{prefix}{patched}"
                    return ["--target", f"{architecture}-redhat-linux"]
    return []


def main() -> None:
    archive = _runfile("deploy/rpm/rpmbuild_root.tar")

    with tempfile.TemporaryDirectory(prefix="openshell-rpmbuild-") as temp_dir:
        temp_root = Path(temp_dir)
        root = temp_root / "root"
        work = temp_root / "work"
        root.mkdir()
        work.mkdir()
        with tarfile.open(archive) as rpm_root:
            rpm_root.extractall(root, filter="tar")

        loader = root / "lib64/ld-linux-x86-64.so.2"
        rpmbuild = root / "usr/bin/rpmbuild"
        rpm_config_dir = root / "usr/lib/rpm"
        rpm_db_path = work / "rpmdb"
        rpm_db_path.mkdir(parents=True, exist_ok=True)
        config_prefix = b"/usr/lib/rpm"
        relocated_prefix = os.fsencode(rpm_config_dir)
        for config_file in rpm_config_dir.rglob("*"):
            if not config_file.is_file():
                continue
            contents = config_file.read_bytes()
            if config_prefix in contents and b"\0" not in contents:
                config_file.write_bytes(
                    contents.replace(config_prefix, relocated_prefix)
                )

        library_path = ":".join(
            str(root / path) for path in ("lib64", "usr/lib64", "lib", "usr/lib")
        )

        environment = os.environ.copy()
        environment.update(
            {
                "HOME": str(work),
                "LC_ALL": "C",
                "PATH": ":".join(
                    [
                        str(root / "usr/bin"),
                        str(root / "bin"),
                        environment.get("PATH", ""),
                    ]
                ),
                "RPM_CONFIGDIR": str(rpm_config_dir),
            }
        )

        rpmbuild_arguments = sys.argv[1:]
        target_arguments = _target_arguments(rpmbuild_arguments, work)
        arguments = [
            str(loader),
            "--library-path",
            library_path,
            str(rpmbuild),
            "--define",
            f"_rpmconfigdir {rpm_config_dir}",
            "--define",
            f"_dbpath {rpm_db_path}",
            *target_arguments,
            *rpmbuild_arguments,
        ]
        os.execve(loader, arguments, environment)


if __name__ == "__main__":
    main()
