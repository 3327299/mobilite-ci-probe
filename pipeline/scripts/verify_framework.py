#!/usr/bin/env python3
"""Validate a game framework bundle before it is registered or embedded.

Three outcomes matter:
  0  complete: framework layout ok, executable is a real arm64 Mach-O, Info.plist parses
  2  binary-only: the executable is fine but the bundle is incomplete (missing
     Info.plist / xcframework wrapper) -- this is what robovmInstall leaves behind
     when bitcode_strip is missing, because installFramework() copies the binary
     first and only writes Info.plist last
  1  unusable: no executable, or it is not arm64 Mach-O -- a full rebuild is needed

Usage:
    python3 verify_framework.py <version-dir> [--name GameRuntime] [--verbose]

<version-dir> is Frameworks/Versions/<id> or any dir containing the bundle.
"""
import os
import struct
import sys

CPU_ARM64 = 0x0100000C
MH_MAGIC, MH_MAGIC_64 = 0xFEEDFACE, 0xFEEDFACF
FAT_MAGIC, FAT_MAGIC_64 = 0xCAFEBABE, 0xCAFEBABF
MIN_SIZE = 4096


def macho_status(path):
    """Return (ok, detail) for a candidate executable."""
    if not os.path.isfile(path):
        return False, "missing"
    size = os.path.getsize(path)
    if size == 0:
        return False, "0 bytes"
    with open(path, "rb") as fh:
        head = fh.read(32)
    if len(head) < 8:
        return False, f"truncated ({size} bytes)"
    be = struct.unpack(">I", head[:4])[0]
    le = struct.unpack("<I", head[:4])[0]
    if be in (MH_MAGIC, MH_MAGIC_64):
        cpu = struct.unpack(">i", head[4:8])[0]
        kind = "thin"
    elif le in (MH_MAGIC, MH_MAGIC_64):
        cpu = struct.unpack("<i", head[4:8])[0]
        kind = "thin"
    elif be in (FAT_MAGIC, FAT_MAGIC_64):
        if len(head) < 16:
            return False, "fat header truncated"
        cpu = struct.unpack(">i", head[8:12])[0]
        kind = "fat"
    else:
        return False, f"not Mach-O (first4={head[:4].hex()})"
    if cpu != CPU_ARM64:
        return False, f"{kind} cputype=0x{cpu & 0xFFFFFFFF:x}, need arm64"
    if size < MIN_SIZE:
        return False, f"{kind}/arm64 but only {size} bytes"
    return True, f"{kind}/arm64, {size} bytes"


def plist_has_key(path, key=b"CFBundleExecutable"):
    try:
        with open(path, "rb") as fh:
            blob = fh.read()
    except OSError:
        return False
    if b"bplist" in blob[:16]:
        return key in blob
    return key in blob and b"<dict" in blob


def main(argv):
    verbose = "--verbose" in argv
    args = [a for a in argv[1:] if not a.startswith("--")]
    name = "GameRuntime"
    if "--name" in argv:
        name = argv[argv.index("--name") + 1]
        args = [a for a in args if a != name]
    if len(args) != 1:
        print("usage: verify_framework.py <version-dir> [--name X] [--verbose]", file=sys.stderr)
        return 1

    root = args[0]
    xcfw = os.path.join(root, name + ".xcframework")
    fw_in_xc = os.path.join(xcfw, "ios-arm64", name + ".framework")
    fw_flat = os.path.join(root, name + ".framework")
    dylib = os.path.join(root, name + ".dylib")

    problems = []

    if os.path.isdir(xcfw):
        binary = os.path.join(fw_in_xc, name)
        ok, detail = macho_status(binary)
        if verbose or not ok:
            print(f"binary: {binary}: {detail}")
        if not ok:
            return 1
        if not plist_has_key(os.path.join(fw_in_xc, "Info.plist")):
            problems.append("framework Info.plist missing/invalid")
        if not plist_has_key(os.path.join(xcfw, "Info.plist"), b"AvailableLibraries"):
            problems.append("xcframework Info.plist missing/invalid")
    elif os.path.isdir(fw_flat):
        binary = os.path.join(fw_flat, name)
        ok, detail = macho_status(binary)
        if verbose or not ok:
            print(f"binary: {binary}: {detail}")
        if not ok:
            return 1
        if not plist_has_key(os.path.join(fw_flat, "Info.plist")):
            problems.append("framework Info.plist missing/invalid")
    else:
        ok, detail = macho_status(dylib)
        if verbose or not ok:
            print(f"binary: {dylib}: {detail}")
        if not ok:
            return 1
        # a bare dylib is a complete-enough payload for the launcher
        print("binary-only layout (dylib) is acceptable")
        return 0

    if problems:
        for p in problems:
            print(f"incomplete: {p}", file=sys.stderr)
        return 2
    print(f"complete: {root}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
