#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
patch_libcc.py — Navicat Premium 18 (macOS arm64) 永久试用补丁

把 libcc.dylib 中的 14 天试用判断函数入口改成:
    mov w0, #1
    ret
使 App 永远认为试用有效。

用法:
    python3 patch_libcc.py <path/to/libcc.dylib> [--dry-run] [--quiet]
"""
import argparse
import hashlib
import os
import sys

# 已知版本原始 libcc.dylib 的 sha256（仅供提示，不强制校验）
KNOWN_SHA256 = {
    "037da53b853022d5bb47a08bfea47ed2ae062877c026ab809a1ef44e17c7bac2": "18.0.6 (build 323)",
    "695f458ea4faa601eba141a5882962493cc25a609706c57719205877802bc257": "18.0.7",
}

# 函数入口(prologue) 20 字节
PROLOGUE = bytes.fromhex(
    "ff0301d1"  # sub  sp, sp, #0x40
    "f65701a9"  # stp  x22, x21, [sp, #0x10]
    "f44f02a9"  # stp  x20, x19, [sp, #0x20]
    "fd7b03a9"  # stp  x29, x30, [sp, #0x30]
    "fdc30091"  # add  x29, sp, #0x30
)
# 函数体内的 14 天常量: add x8, x0, #0x127000 ; add x2, x8, #0x500
DAY14_SIG = bytes.fromhex("089c4491" "02011491")

# 补丁: mov w0, #1 ; ret
PATCH = bytes.fromhex("20008052" "c0035fd6")

# 已打补丁特征: 补丁 8 字节 + 原函数第 9~24 字节
# 入口被覆盖 8 字节后，紧随其后的是原函数第 9~24 字节
PATCHED_SIG = PATCH + bytes.fromhex("f44f02a9")
PATCHED_TAIL = bytes.fromhex("fd7b03a9" "fdc30091" "f40301aa" "f30300aa")

SUB_SP_40 = bytes.fromhex("ff0301d1")  # sub sp, sp, #0x40


def find_all(data: bytes, pat: bytes):
    out = []
    i = 0
    while True:
        i = data.find(pat, i)
        if i < 0:
            return out
        out.append(i)
        i += 1


def find_patched(data: bytes):
    """检测是否已经打过补丁，返回偏移或 None。"""
    for p in find_all(data, PATCHED_SIG):
        if data[p + 12:p + 12 + len(PATCHED_TAIL)] == PATCHED_TAIL:
            return p
    return None


def locate(data: bytes):
    """返回 (函数入口偏移, 定位方式) 或 (None, None)。"""
    hits = find_all(data, PROLOGUE)
    if len(hits) == 1:
        return hits[0], "prologue"
    if hits:
        day14 = find_all(data, DAY14_SIG)
        cands = [h for h in hits if any(h < c < h + 0x800 for c in day14)]
        if len(cands) == 1:
            return cands[0], "prologue+14d"
        if cands:
            return cands[0], "prologue+14d(multi)"
    # prologue 变化时: 先用 14 天常量回扫
    for c in find_all(data, DAY14_SIG):
        for back in range(0x10, 0x1000, 4):
            p = c - back
            if p < 0:
                break
            if data[p:p + 4] == SUB_SP_40 and data[p:p + 20] == PROLOGUE:
                return p, "day14-backscan"
    return None, None


def main():
    ap = argparse.ArgumentParser(description="Navicat 18 (macOS) 永久试用补丁")
    ap.add_argument("libcc", help="libcc.dylib 路径")
    ap.add_argument("--dry-run", action="store_true", help="只定位，不写入")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args()

    path = os.path.expanduser(args.libcc)
    if not os.path.isfile(path):
        sys.exit(f"[x] 文件不存在: {path}")

    data = bytearray(open(path, "rb").read())

    # 先检测是否已经打过补丁（此时函数入口已被覆盖，无法再按 prologue 定位）
    patched_at = find_patched(bytes(data))
    if patched_at is not None:
        print(f"[=] 已经打过补丁（偏移 0x{patched_at:X}），无需重复操作")
        return

    sha = hashlib.sha256(data).hexdigest()
    if not args.quiet:
        print(f"[*] 文件: {path}")
        print(f"[*] sha256: {sha}")
        if sha not in KNOWN_SHA256:
            print("[!] 与已知 18.0.6 / 18.0.7 的 hash 都不同（可能是新版本），尝试自动定位…")
        else:
            print(f"[*] 识别为 Navicat {KNOWN_SHA256[sha]} 的 libcc.dylib")

    off, how = locate(bytes(data))
    if off is None:
        sys.exit("[x] 没定位到试用判断函数。请参考 docs/analysis.md 手动定位，"
                 "或把该版本的 libcc.dylib 提到 issue 里。")

    if not args.quiet:
        print(f"[+] 定位成功: 文件偏移 0x{off:X}  (方式: {how})")
        print(f"    当前字节: {data[off:off+8].hex()}")

    if args.dry_run:
        print("[*] --dry-run：只定位，不写入")
        return

    data[off:off + 8] = PATCH
    with open(path, "wb") as f:
        f.write(data)
    print(f"[+] 已打补丁: 0x{off:X} -> {PATCH.hex()}")


if __name__ == "__main__":
    main()
