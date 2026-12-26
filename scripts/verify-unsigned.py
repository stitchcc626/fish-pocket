#!/usr/bin/env python3
"""Verify that an unpacked iOS bundle contains no embedded code signatures."""
import os, struct, sys

FAT_MAGIC = 0xcafebabe
FAT_CIGAM = 0xbebafeca
MH_MAGIC = 0xfeedface
MH_CIGAM = 0xcefaedfe
MH_MAGIC_64 = 0xfeedfacf
MH_CIGAM_64 = 0xcffaedfe
LC_CODE_SIGNATURE = 0x1d

def slices(data, off=0):
    magic = struct.unpack_from("<I", data, off)[0]
    if magic in (MH_MAGIC, MH_MAGIC_64, MH_CIGAM, MH_CIGAM_64):
        return [(off, magic)]
    if magic in (FAT_MAGIC, FAT_CIGAM):
        n = struct.unpack_from(">I" if magic == FAT_MAGIC else "<I", data, off + 4)[0]
        out = []
        for i in range(n):
            fat_arch = off + 8 + i * 20
            if magic == FAT_MAGIC:
                o = struct.unpack_from(">I", data, fat_arch + 8)[0]
            else:
                o = struct.unpack_from("<I", data, fat_arch + 8)[0]
            out += slices(data, off + o)
        return out
    return []

def signed_slices(path):
    data = open(path, "rb").read()
    found = []
    for off, magic in slices(data):
        le = magic in (MH_MAGIC, MH_MAGIC_64)
        is64 = magic in (MH_MAGIC_64, MH_CIGAM_64)
        e = "<" if le else ">"
        hdr = 32 if is64 else 28
        ncmds = struct.unpack_from(e + "I", data, off + 16)[0]
        p = off + hdr
        for _ in range(ncmds):
            cmd, sz = struct.unpack_from(e + "II", data, p)
            if cmd == LC_CODE_SIGNATURE:
                found.append(off)
            p += sz
    return found

def main(root):
    bad, n = [], 0
    for d, _, files in os.walk(root):
        if os.path.basename(d) == "_CodeSignature":
            bad.append(d + " (directory)")
        for f in files:
            p = os.path.join(d, f)
            if os.path.islink(p) or not os.path.isfile(p):
                continue
            try:
                with open(p, "rb") as fh:
                    head = fh.read(8)
                if len(head) >= 4 and (struct.unpack("<I", head[:4])[0] in (MH_MAGIC, MH_CIGAM, MH_MAGIC_64, MH_CIGAM_64, FAT_MAGIC, FAT_CIGAM)
                                      or struct.unpack(">I", head[:4])[0] == FAT_MAGIC):
                    n += 1
                    if signed_slices(p):
                        bad.append(p)
            except OSError:
                pass
    print(f"checked {n} Mach-O files; unsigned={n - len([b for b in bad if 'directory' not in b])} issues={len(bad)}")
    for b in bad[:80]:
        print("  BAD:", b)
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "Payload"))
