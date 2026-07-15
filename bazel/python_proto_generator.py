# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Generate package-relative Python protobuf and gRPC modules."""

from __future__ import annotations

import argparse
import re
from pathlib import Path

from grpc_tools import protoc


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-anchor", required=True, type=Path)
    parser.add_argument("--proto-path", required=True, type=Path)
    parser.add_argument("protos", nargs="+", type=Path)
    args = parser.parse_args()

    output_dir = args.output_anchor.parent
    output_dir.mkdir(parents=True, exist_ok=True)
    grpc_include = Path(protoc.__file__).resolve().parent / "_proto"
    result = protoc.main(
        [
            "grpc_tools.protoc",
            f"-I{args.proto_path}",
            f"-I{grpc_include}",
            f"--python_out={output_dir}",
            f"--pyi_out={output_dir}",
            f"--grpc_python_out={output_dir}",
            *[str(proto) for proto in args.protos],
        ]
    )
    if result:
        return result

    for generated in output_dir.glob("*_pb2*.py"):
        contents = generated.read_text(encoding="utf-8")
        contents = re.sub(
            r"^import ([A-Za-z0-9_]+_pb2) as ",
            r"from . import \1 as ",
            contents,
            flags=re.MULTILINE,
        )
        generated.write_text(contents, encoding="utf-8")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
