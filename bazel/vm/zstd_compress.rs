// SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
// SPDX-License-Identifier: Apache-2.0

use std::env;
use std::fs::File;
use std::io;

fn main() -> io::Result<()> {
    let mut args = env::args_os().skip(1);
    let input = args.next().expect("usage: zstd_compress INPUT OUTPUT");
    let output = args.next().expect("usage: zstd_compress INPUT OUTPUT");
    assert!(args.next().is_none(), "usage: zstd_compress INPUT OUTPUT");

    let mut input = File::open(input)?;
    let output = File::create(output)?;
    let mut encoder = zstd::stream::write::Encoder::new(output, 19)?;
    encoder.include_checksum(true)?;
    io::copy(&mut input, &mut encoder)?;
    encoder.finish()?;
    Ok(())
}
