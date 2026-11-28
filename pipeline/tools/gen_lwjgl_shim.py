#!/usr/bin/env python3
"""
从 ScanRefs 的引用清单生成 org/lwjgl 的"签名精确"替身类。

为什么不用 GenStubs 那套：那个是给 java.* 造空壳（返回 0/null 就够）。
LWJGL 的替身必须是签名一字不差（MC 的字节码里写着描述符），否则 AOT 链接期
直接找不到方法；而运行期"找不到就静默返回 0"又不能接受——所以没实现的方法
一律 throw，把名字带出来。

用法：python3 gen_lwjgl_shim.py <refs.txt> <out_dir> [--dry-run]
"""
import os
import re
import sys

# 这个词表里都是"手写"的类：生成器不碰它们的文件
HANDWRITTEN = {
    "org/lwjgl/system/MemoryUtil",
    "org/lwjgl/system/MemoryUtil$MemoryAllocator",
    "org/lwjgl/system/MemoryStack",
    "org/lwjgl/system/Pointer",
    "org/lwjgl/PointerBuffer",
    "org/lwjgl/BufferUtils",
    "org/lwjgl/Version",
    "org/lwjgl/opengl/GL",
    "org/lwjgl/opengl/GLCapabilities",
    "org/lwjgl/opengl/GL11",
    "org/lwjgl/openal/AL",
    "org/lwjgl/openal/ALC",
    "org/lwjgl/openal/ALCapabilities",
    "org/lwjgl/openal/ALCCapabilities",
    "org/lwjgl/glfw/GLFW",
    "org/lwjgl/glfw/GLFWVidMode",
    "org/lwjgl/glfw/GLFWVidMode$Buffer",
    "org/lwjgl/glfw/GLFWImage",
    "org/lwjgl/glfw/GLFWImage$Buffer",
    "org/lwjgl/glfw/Callbacks",
    "org/lwjgl/glfw/GLFWErrorCallback",
    "org/lwjgl/glfw/GLFWMonitorCallback",
    "org/lwjgl/glfw/GLFWWindowCloseCallback",
    "org/lwjgl/glfw/GLFWDropCallback",
}

PRIM = {"V": "void", "Z": "boolean", "B": "byte", "C": "char",
        "S": "short", "I": "int", "J": "long", "F": "float", "D": "double"}


def parse_type(desc, i):
    c = desc[i]
    if c == "[":
        t, j = parse_type(desc, i + 1)
        return t + "[]", j
    if c == "L":
        j = desc.index(";", i)
        return desc[i + 1:j].replace("/", ".").replace("$", "."), j + 1
    if c in PRIM:
        return PRIM[c], i + 1
    raise ValueError("bad desc %r at %d" % (desc, i))


def parse_method(desc):
    assert desc[0] == "("
    i, params = 1, []
    while desc[i] != ")":
        t, i = parse_type(desc, i)
        params.append(t)
    ret, _ = parse_type(desc, i + 1)
    return params, ret


def main():
    refs = sys.argv[1]
    out = sys.argv[2]
    dry = "--dry-run" in sys.argv

    classes = {}  # owner -> {"kind": "class"|"interface", "methods": set, "fields": set}

    def slot(owner):
        return classes.setdefault(owner, {"kind": "class", "methods": set(), "fields": set()})

    for line in open(refs, encoding="utf-8"):
        parts = line.split()
        if len(parts) < 2 or not parts[0] in ("C", "I", "M", "F"):
            continue
        kind, owner = parts[0], parts[1]
        if not owner.startswith("org/lwjgl"):
            continue
        s = slot(owner)
        if kind == "I":
            s["kind"] = "interface"
        elif kind == "M":
            name, desc, st = parts[2], parts[3], parts[4]
            s["methods"].add((name, desc, st == "1"))
        elif kind == "F":
            name, desc, st = parts[2], parts[3], parts[4]
            s["fields"].add((name, desc, st == "1"))

    emitted = skipped = 0
    for owner, s in sorted(classes.items()):
        if owner in HANDWRITTEN:
            skipped += 1
            continue
        outer, inner = owner, None
        if "$" in owner:
            outer, inner = owner.split("$", 1)
        pkg, cls = outer.rsplit("/", 1)
        path = os.path.join(out, pkg.replace("/", os.sep), cls + ".java")
        body = []
        # 内层成员单独收
        for (name, desc, static) in sorted(s["methods"]):
            if name == "<init>":
                body.append("    public %s() { }" % (inner or cls))
                continue
            params, ret = parse_method(desc)
            args = ", ".join("p%d" % i for i in range(len(params)))
            sig = ", ".join("%s p%d" % (t, i) for i, t in enumerate(params))
            mod = "public static" if static else "public"
            call = "%s.%s" % (cls + ("." + inner if inner else ""), name)
            if ret == "void":
                impl = 'throw org.lwjgl.MobiShim.nyi("%s");' % call
            else:
                impl = 'throw org.lwjgl.MobiShim.nyi("%s");' % call
            body.append("    %s %s %s(%s) { %s }" % (mod, ret, name, sig, impl))
        for (name, desc, static) in sorted(s["fields"]):
            t, _ = parse_type(desc, 0)
            body.append("    %s %s %s;" % ("public static" if static else "public", t, name))
        text = "package %s;\n\npublic class %s {\n%s\n}\n" % (
            pkg.replace("/", "."), cls, "\n".join(body) if body else "    private %s() { }" % cls)
        if dry:
            print(text)
        else:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            open(path, "w", encoding="utf-8").write(text)
        emitted += 1
    sys.stderr.write("generated %d files, skipped %d handwritten\n" % (emitted, skipped))


main()
