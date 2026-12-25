#!/usr/bin/env python3
"""A module-definition file (.def) from a Windows DLL's export table, for an import library made with llvm-dlltool when an
SDK ships none (OldUnreal 227's: scripts/build-lighting.sh).

    tools/pe_exports_def.py <dll> <out.def>
    llvm-dlltool -m i386 -d <out.def> -l <out.lib>          (i386:x86-64 for a 64-bit DLL)

Names are written as exported (C++ names keep their Microsoft decoration); forwarded exports are left out.
"""
import struct
import sys


def exports(path):
    d = open(path, "rb").read()
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    magic = struct.unpack_from("<H", d, pe + 24)[0]
    x64 = magic == 0x20B
    nsec = struct.unpack_from("<H", d, pe + 6)[0]
    opt = struct.unpack_from("<H", d, pe + 20)[0]
    ddir = pe + 24 + (112 if x64 else 96)
    exp_rva, exp_size = struct.unpack_from("<II", d, ddir)
    secs = []
    o = pe + 24 + opt
    for _ in range(nsec):
        vs, va, rs, ro = struct.unpack_from("<IIII", d, o + 8)
        secs.append((va, max(vs, rs), ro))
        o += 40

    def off(rva):
        for va, size, ro in secs:
            if va <= rva < va + size:
                return ro + rva - va
        raise ValueError(f"rva {rva:#x} outside the sections")

    e = off(exp_rva)
    name = d[off(struct.unpack_from("<I", d, e + 12)[0]):].split(b"\0", 1)[0].decode()
    nfun, nnames, afun, anames, aords = struct.unpack_from("<IIIII", d, e + 20)
    out = []
    for i in range(nnames):
        n = d[off(struct.unpack_from("<I", d, off(anames) + 4 * i)[0]):].split(b"\0", 1)[0].decode()
        ordinal = struct.unpack_from("<H", d, off(aords) + 2 * i)[0]
        target = struct.unpack_from("<I", d, off(afun) + 4 * ordinal)[0]
        if exp_rva <= target < exp_rva + exp_size:
            continue                                    # forwarded to another DLL
        out.append(n)
    return name, x64, out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    name, x64, names = exports(sys.argv[1])
    with open(sys.argv[2], "w") as f:
        f.write(f"LIBRARY {name}\nEXPORTS\n")
        for n in names:
            f.write(f"    {n}\n")
    print(f"{sys.argv[2]}: {len(names)} exports of {name} ({'x64' if x64 else 'x86'})")


if __name__ == "__main__":
    main()
