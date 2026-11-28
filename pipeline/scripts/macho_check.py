#!/usr/bin/env python3
"""Validate a file is a real Mach-O arm64 binary, not a 0-byte / text placeholder.

MobiVM's FrameworkTarget.doInstall runs three Xcode toolchain steps after linking
(generateDsym -> dsymutil, strip -> strip -x, and stripBitcode -> bitcode_strip).
On current Xcode the bitcode_strip helper is gone, so install() can throw *after*
the framework directory was already created, leaving a framework shell with no
usable executable. This script is the gate that catches that.

Usage:
    python3 macho_check.py <file>            # silent, exit 0 ok / 1 bad
    python3 macho_check.py --verbose <file>  # print details

Exit codes: 0 ok, 1 not a Mach-O, 2 missing / empty.
"""
import os
import struct
import sys

MH_MAGIC = 0xFEEDFACE
MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF

CPU_TYPE_ARM64 = 0x0100000C
CPU_TYPE_ARM64_32 = 0x0200000C

MIN_PLAUSIBLE_SIZE = 4096


def describe(path):
    if not os.path.exists(path):
        return 2, "missing"
    size = os.path.getsize(path)
    if size == 0:
        return 2, "empty"
    with open(path, "rb") as fh:
        head = fh.read(32)
    if len(head) < 8:
        return 1, f"too short ({size} bytes)"
    magic_be = struct.unpack(">I", head[0:4])[0]
    magic_le = struct.unpack("<I", head[0:4])[0]
    if magic_be in (MH_MAGIC, MH_MAGIC_64):
        cputype = struct.unpack(">i", head[4:8])[0]
        kind = "thin"
    elif magic_le in (MH_MAGIC, MH_MAGIC_64):
        cputype = struct.unpack("<i", head[4:8])[0]
        kind = "thin"
    elif magic_be in (FAT_MAGIC, FAT_MAGIC_64):
        if len(head) < 16:
            return 1, "fat header truncated"
        nfat = struct.unpack(">I", head[4:8])[0]
        cputype = struct.unpack(">i", head[8:12])[0]
        kind = f"fat({nfat})"
    else:
        return 1, f"not Mach-O (first4={head[0:4].hex()})"

    arch = {
        CPU_TYPE_ARM64: "arm64",
        CPU_TYPE_ARM64_32: "arm64_32",
    }.get(cputype, f"cputype=0x{cputype:x}")
    if size < MIN_PLAUSIBLE_SIZE:
        return 1, f"{kind}/{arch} but implausibly small ({size} bytes)"
    if arch != "arm64":
        return 1, f"{kind}/{arch} (device needs arm64)"
    return 0, f"{kind}/{arch}, {size} bytes"


def main(argv):
    verbose = False
    args = [a for a in argv[1:] if a != "--verbose"]
    verbose = "--verbose" in argv
    if len(args) != 1:
        print("usage: macho_check.py [--verbose] <file>", file=sys.stderr)
        return 2
    code, detail = describe(args[0])
    if verbose or code != 0:
        print(f"{args[0]}: {detail}", file=sys.stderr)
    return code


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
