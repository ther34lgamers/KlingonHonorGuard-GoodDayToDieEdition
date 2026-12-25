#!/usr/bin/env python3
"""Patch a copy of OldUnreal 227k's XOpenGLDrv sources (scripts/build-xopengl227.sh): Unreal Gold's and Klingon Honor Guard's desktop driver.

  patch_xopengl227.py <copy of sdk/XOpenGLDrv>

One change: the materials layer's normal maps (packages NabNrm*, NabMaterials.h) are not drawn in mirrored views. Their reflections made
what a mirror shows brighter than the games draw it (docs/RENDERERS.md "Mirrors again"; the same rule as in NabGpuDrv, the patched 469
XOpenGLDrv and SoftDrv). Bump maps of other packages are drawn as 227 draws them. NABGPU_MIRROR_MATERIALS=1 (environment): with them.
"""
import os
import sys

HELPER = '''#include "NabMaterials.h"
// A mirrored view and one of the materials layer's normal maps (not drawn there).
static bool NabPlainView(const FSceneNode* Frame, UObject* Bump)
{
	static const bool With = getenv("NABGPU_MIRROR_MATERIALS") != NULL;
	return !With && Frame->Mirror < 0.f && Bump && NabIsMaterialMap(Bump);
}
'''
EDITS = {
    "Src/DrawComplex.cpp": [
        ('#include "XOpenGL.h"\n', '#include "XOpenGL.h"\n' + HELPER),
        ("	const bool HasBumpMapPtr = Surface.BumpMap != nullptr;\n", "	const bool HasBumpMapPtr = Surface.BumpMap != nullptr && !NabPlainView(Frame, Surface.BumpMap->Texture);\n"),
        ("	if (Surface.BumpMap && BumpMaps)\n", "	if (Surface.BumpMap && BumpMaps && !NabPlainView(Frame, Surface.BumpMap->Texture))\n"),
    ],
    "Src/DrawGouraud.cpp": [
        ('#include "XOpenGL.h"\n', '#include "XOpenGL.h"\n' + HELPER),
        ("	const bool HasBumpMapPtr = Info.Texture && Info.Texture->BumpMap;\n", "	const bool HasBumpMapPtr = Info.Texture && Info.Texture->BumpMap && !NabPlainView(Frame, Info.Texture->BumpMap);\n"),
        ("	if (Info.Texture && Info.Texture->BumpMap && BumpMaps)\n", "	if (Info.Texture && Info.Texture->BumpMap && BumpMaps && !NabPlainView(Frame, Info.Texture->BumpMap))\n"),
    ],
}


def main(a):
    if len(a) != 1:
        print(__doc__)
        return 2
    for rel, edits in EDITS.items():
        p = os.path.join(a[0], rel)
        s = open(p, encoding="latin-1", newline="").read()
        crlf = "\r\n" in s
        for old, new in edits:
            if crlf:
                old, new = old.replace("\n", "\r\n"), new.replace("\n", "\r\n")
            if new in s:
                continue
            if s.count(old) != 1:
                sys.exit(f"{rel}: anchor found {s.count(old)} times (expected 1):\n{old[:100]}")
            s = s.replace(old, new)
        open(p, "w", encoding="latin-1", newline="").write(s)
    print("patched", a[0])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
