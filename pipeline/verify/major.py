#!/usr/bin/env python3
"""Check that every .class entry has major version 52 (Java 8).

Fallback for runners without a JRE 8: it proves the version field only,
it does not prove that the JRE 8 verifier accepts the bytecode.
"""
import os
import sys
import zipfile


def scan(path, bad, cnt):
    try:
        z = zipfile.ZipFile(path)
    except Exception as e:  # noqa: BLE001
        bad.append((path, "<open>", str(e)))
        return
    with z:
        for n in z.namelist():
            if not n.endswith(".class"):
                continue
            cnt[0] += 1
            b = z.read(n)[:8]
            if len(b) < 8 or b[:4] != b"\xca\xfe\xba\xbe":
                bad.append((path, n, "bad-header"))
                continue
            major = int.from_bytes(b[6:8], "big")
            if major != 52:
                bad.append((path, n, major))


def jars(arg):
    if os.path.isdir(arg):
        for root, _dirs, files in os.walk(arg):
            for f in files:
                if f.endswith(".jar"):
                    yield os.path.join(root, f)
    else:
        yield arg


def main(argv):
    if len(argv) < 2:
        print("usage: major.py <jar-or-dir> [...]", file=sys.stderr)
        return 1
    bad = []
    cnt = [0]
    for a in argv[1:]:
        for j in jars(a):
            scan(j, bad, cnt)
    for p in bad[:30]:
        print("NOT-52: %s :: %s :: %s" % p)
    print("classes: %d, non-52: %d" % (cnt[0], len(bad)))
    return 0 if not bad else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
