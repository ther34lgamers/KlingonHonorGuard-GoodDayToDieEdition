#!/usr/bin/env python3
"""Let OldUnreal 227k's SDLDrv (Linux; SDL3) see a gamepad's D-pad (its hat).

  patch_sdldrv_hat.py <SDLDrv.so> [--check]

USDLViewport::UpdateInput takes a hat event only when `Event.jhat.which == Client->JoystickNumber`: SDL3's `which` is the
joystick's instance ID (1 and up), JoystickNumber the index into SDL_GetJoysticks (0 and up), so the test never holds and
the D-pad does nothing (227k's SDK, SDLDrv/Src/SDLViewport.cpp, SDL_EVENT_JOYSTICK_HAT_MOTION). SDLDrv opens one joystick,
so the patch drops that test: the hat number and UseJoystick are still checked, and the D-pad arrives as IK_Joy13 (up),
IK_Joy14 (down), IK_Joy15 (left), IK_Joy16 (right). Found by its bytes in the x86-64, i386 and aarch64 builds (another
build is refused rather than patched blindly); a copy is kept as <file>.orig.
"""
import re, shutil, sys

NOP6 = b"\x66\x0f\x1f\x44\x00\x00"
# x86-64: cmp $0x602,%eax; jne; mov 0x60(%rsp),%eax; cmp 0x118(%rbp),%eax; [jne]
X64 = (re.compile(rb"\x3d\x02\x06\x00\x00\x0f\x85....\x8b\x44\x24\x60\x3b\x85\x18\x01\x00\x00(\x0f\x85....)", re.S), NOP6)
# i386: cmp $0x602,%eax; jne; mov 0xb0(%esp),%eax; mov 0xc(%esp),%ecx; cmp 0xf0(%ecx),%eax; [jne]
X86 = (re.compile(rb"\x3d\x02\x06\x00\x00\x0f\x85....\x8b\x84\x24\xb0\x00\x00\x00\x8b\x4c\x24\x0c\x3b\x81\xf0\x00\x00\x00(\x0f\x85....)", re.S), NOP6)
# aarch64: cmp w8,#0x602; b.ne; ldr w8,[sp,#0x18]; ldr w9,[x22,#0x118]; cmp w8,w9; [b.ne]
A64 = (re.compile(rb"\x1f\x09\x18\x71...\x54\xe8\x1b\x40\xb9\xc9\x1a\x41\xb9\x1f\x01\x09\x6b(...\x54)", re.S), b"\x1f\x20\x03\xd5")


def main(a):
    if len(a) < 2: print(__doc__); return 2
    path = a[1]; d = bytearray(open(path, "rb").read())
    machine = int.from_bytes(d[18:20], "little")
    pat, nop = {62: X64, 3: X86, 183: A64}.get(machine, (None, None))
    if pat is None: sys.exit(f"{path}: not an x86-64, i386 or aarch64 ELF file")
    hits = list(pat.finditer(bytes(d)))
    if not hits:
        done = re.compile(pat.pattern.replace(rb"(\x0f\x85....)", re.escape(nop)).replace(rb"(...\x54)", re.escape(nop)), re.S)
        if len(list(done.finditer(bytes(d)))) == 1: print("already patched"); return 0
        sys.exit(f"{path}: expected the hat check once, found none (another 227 build?)")
    if len(hits) != 1: sys.exit(f"{path}: expected the hat check once, found {len(hits)}")
    at = hits[0].start(1)
    print(f"hat check at file offset {at:#x}" + ("" if "--check" in a else ": the D-pad now arrives as Joy13..Joy16"))
    if "--check" in a: return 0
    shutil.copyfile(path, path + ".orig")
    d[at:at + len(nop)] = nop
    open(path, "wb").write(d)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
