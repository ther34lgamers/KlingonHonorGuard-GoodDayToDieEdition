#!/usr/bin/env python3
"""Stop OldUnreal 227k's Linux script compiler (Editor.so, ELF x86-64, aarch64 or i386) crashing on a None constant.

  patch_ucc_none.py <Editor.so> [--check]

FToken::AttemptToConvertConstant, converting an object constant to an object property, checks that the constant's class
is the property's class or a child of it:

    cmp %rax,%rcx; je accept          (same class)
    <11 bytes of padding>
  loop: mov 0x50(%rcx),%rcx            (rcx = rcx->SuperField)
    cmp %rax,%rcx; je found; test %rcx,%rcx; jne loop

For `None` the constant has no class (rcx = NULL) and the first `mov` faults: every `X = None` or `F(None)` in a class
crashes 227k's Linux ucc (its Windows UCC.exe compiles them; Klingon Honor Guard has them everywhere). The patch puts
`test %rcx,%rcx; je accept` into the padding: None converts to any object type, as it does on Windows. A copy is kept as
<file>.orig. Found by its bytes, so another build of the file is refused rather than patched blindly.
aarch64 (SystemARM64): `cmp x9,x8; b.eq accept; nop; nop; loop: ldr x9,[x9,#0x50] ...`; the first nop becomes
`cbz x9, accept`.
i386 (System, 227k's x86 build): `cmp %eax,%ecx; je accept; nopl 0x0(%eax) (7 bytes); loop: mov 0x30(%ecx),%ecx ...`; the
padding becomes `test %ecx,%ecx; je accept; nopl (%eax)`.
"""
import re, shutil, sys

PAT = re.compile(rb"\x48\x39\xc1\x74(.)\x66\x66\x2e\x0f\x1f\x84\x00\x00\x00\x00\x00"
                 rb"\x48\x8b\x49\x50\x48\x39\xc1\x74\x05\x48\x85\xc9\x75\xf2", re.S)
DONE = re.compile(rb"\x48\x39\xc1\x74(.)\x48\x85\xc9\x74(.)\x66\x0f\x1f\x44\x00\x00"
                  rb"\x48\x8b\x49\x50\x48\x39\xc1\x74\x05\x48\x85\xc9\x75\xf2", re.S)


# aarch64: cmp x9,x8; b.eq <imm>; nop; nop; ldr x9,[x9,#0x50]; cmp x9,x8; ccmp x9,#0,#4,ne; b.ne loop
A64 = re.compile(rb"\x3f\x01\x08\xeb(....)\x1f\x20\x03\xd5\x1f\x20\x03\xd5\x29\x29\x40\xf9\x3f\x01\x08\xeb\x24\x19\x40\xfa", re.S)
A64_DONE = re.compile(rb"\x3f\x01\x08\xeb(....)(....)\x1f\x20\x03\xd5\x29\x29\x40\xf9\x3f\x01\x08\xeb\x24\x19\x40\xfa", re.S)


def patch_a64(path, d, check):
    hits = list(A64.finditer(bytes(d)))
    if not hits:
        for m in A64_DONE.finditer(bytes(d)):
            if (int.from_bytes(m.group(2), "little") & 0xff00001f) == 0xb4000009: print("already patched"); return 0
        sys.exit(f"{path}: expected the class check once, found {len(hits)} (another 227 build?)")
    if len(hits) != 1: sys.exit(f"{path}: expected the class check once, found {len(hits)}")
    at = hits[0].start(); beq = int.from_bytes(d[at + 4:at + 8], "little")
    if beq & 0xff00001f != 0x54000000: sys.exit("unexpected branch in the class check")
    imm19 = (beq >> 5) & 0x7ffff                        # b.eq target = (at+4) + imm19*4; cbz at at+8 -> imm19 - 1
    print(f"class check of object constants at file offset {at:#x}" + ("" if check else ": a None constant now converts"))
    if check: return 0
    shutil.copyfile(path, path + ".orig")
    d[at + 8:at + 12] = (0xb4000000 | ((imm19 - 1) << 5) | 9).to_bytes(4, "little")      # cbz x9, accept
    open(path, "wb").write(d)
    return 0


# i386: cmp %eax,%ecx; je <rel8>; nopl 0x0(%eax); loop: mov 0x30(%ecx),%ecx; cmp %eax,%ecx; je +4; test %ecx,%ecx; jne loop
X86 = re.compile(rb"\x39\xc1\x74(.)\x0f\x1f\x80\x00\x00\x00\x00\x8b\x49\x30\x39\xc1\x74\x04\x85\xc9\x75\xf5", re.S)
X86_DONE = re.compile(rb"\x39\xc1\x74(.)\x85\xc9\x74(.)\x0f\x1f\x00\x8b\x49\x30\x39\xc1\x74\x04\x85\xc9\x75\xf5", re.S)


def patch_x86(path, d, check):
    hits = list(X86.finditer(bytes(d)))
    if not hits and len(list(X86_DONE.finditer(bytes(d)))) == 1: print("already patched"); return 0
    if len(hits) != 1: sys.exit(f"{path}: expected the class check once, found {len(hits)} (another 227 build?)")
    at = hits[0].start(); rel8 = d[at + 3]                # je accept, relative to the padding at at+4
    if rel8 >= 0x80 or rel8 < 4: sys.exit("unexpected jump in the class check")
    print(f"class check of object constants at file offset {at:#x}" + ("" if check else ": a None constant now converts"))
    if check: return 0
    shutil.copyfile(path, path + ".orig")
    d[at + 4:at + 11] = b"\x85\xc9" + b"\x74" + bytes([rel8 - 4]) + b"\x0f\x1f\x00"     # test %ecx,%ecx; je accept; nopl (%eax)
    open(path, "wb").write(d)
    return 0


def main(a):
    if len(a) < 2: print(__doc__); return 2
    path = a[1]; d = bytearray(open(path, "rb").read())
    if d.startswith(b"\x7fELF\x01") and int.from_bytes(d[18:20], "little") == 3: return patch_x86(path, d, "--check" in a)   # EM_386
    if not d.startswith(b"\x7fELF\x02"): sys.exit(f"{path}: not an x86-64, aarch64 or i386 ELF file")
    if int.from_bytes(d[18:20], "little") == 183: return patch_a64(path, d, "--check" in a)     # EM_AARCH64
    hits = list(PAT.finditer(bytes(d)))
    if not hits and len(list(DONE.finditer(bytes(d)))) == 1: print("already patched"); return 0
    if len(hits) != 1: sys.exit(f"{path}: expected the class check once, found {len(hits)} (another 227 build?)")
    at = hits[0].start(); rel8 = d[at + 4]
    if rel8 >= 0x80 or rel8 < 5: sys.exit("unexpected jump in the class check")
    print(f"class check of object constants at file offset {at:#x}" + ("" if "--check" in a else ": a None constant now converts"))
    if "--check" in a: return 0
    shutil.copyfile(path, path + ".orig")
    d[at + 5:at + 16] = b"\x48\x85\xc9" + b"\x74" + bytes([rel8 - 5]) + b"\x66\x0f\x1f\x44\x00\x00"
    open(path, "wb").write(d)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
