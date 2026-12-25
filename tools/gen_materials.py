#!/usr/bin/env python3
"""Klingon Honor Guard materials: normal maps and reflectivity for the level textures, generated from the player's own install.
(After tools/gen_materials.py, Unreal Gold's; the same machinery: tools/material_maps.py, tools/bcn.py.)

  gen_materials.py list     [--game DIR] [--meshes]            the level textures (every map's Texture imports from Textures/*.utx);
                                                               --meshes: the mesh skins (MESH_PACKAGES) instead
  gen_materials.py classes  [--game DIR] [--meshes]            each texture's class (listed, or identified: marked '?')
  gen_materials.py sheets   <outdir> [--game DIR] [--unlisted] [--meshes]
                                                               contact sheets (12 x 10, index, name, predicted class) for
                                                               identifying by eye
  gen_materials.py train    [--game DIR]                       features of the listed textures -> the fallback's table (committed)
  gen_materials.py generate [--game DIR] [--out DIR] [--only SUBSTR]
                                                               normal maps + package sources (default build/khg/materials)

Identification: src/materials/khg-materials.txt names the class of every level texture the game's maps use (one
texture package per level, Klingon_03 .. klingon_20c), identified by eye from `sheets`; a texture it does not list (a custom
map's) is identified from 17 colour and structure statistics (mesh skins only ever from the list: unlisted ones get none), the 9 nearest listed textures voting (khg-features.json, made by
`train`; until there is one, Unreal Gold's table). The class picks a preset (tools/material_maps.py) and the normal map is derived
from the texture and written as DXT5 that both kinds of renderer read (x in alpha, y in green for NabGpuDrv's material shading;
the full normal in red/green/blue for 227's XOpenGLDrv bump mapping).

Output, one package per texture package P that has any: <out>/NabNrm_P/{Classes/NabNrm_P.uc, Textures/*.dds, NabNrm_P.int}
(compiled by tools/make_game_data.py's materials step), NabNrm_P.int: [Materials] Group.Name=<reflection>;<gloss>;
<metal tint>;<class>, read by Klingons.KhgMaterials. Made from the player's game data: built locally, never committed or published.
"""
import argparse, collections, itertools, json, os, re, shutil, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
GAME_FOLDER = os.path.dirname(HERE)
root = os.path.dirname(os.path.dirname(GAME_FOLDER))
if not os.path.exists(os.path.join(root, "tools/uepkg.py")): root = GAME_FOLDER
sys.path.insert(0, os.path.join(root, "tools"))
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd
import uepkg, bcn, material_maps as mm

LIST = os.path.join(GAME_FOLDER, "src/materials/khg-materials.txt")
FEATURES = os.path.join(GAME_FOLDER, "src/materials/khg-features.json")
FEATURES_UNREAL = os.path.join(root, "src/materials/ugold-features.json")
# effect packages (sprites, weapon effects): not lit surfaces
EXCLUDE_PKG = re.compile(r"(?i)fx\d*$|sky|effects|fire|palettes")
CLASSES = ["stone", "marble", "rock", "ground", "wood", "metal", "glass", "fabric", "organic", "hide", "plant", "graphic", "painted", "plastic", "none"]
# Mesh skins: the game's art in the original Klingons.u (no groups; at run time in package Klingons, as the port's art package
# loads under that name) and the player-skin packages. {file: runtime package name or None (the file's)}
MESH_PACKAGES = {"System/Klingons.u": "Klingons", "Textures/DMMaleSkins.utx": None, "Textures/DMFemaleSkins.utx": None,
                 "Textures/DMVacSuitSkins.utx": None, "Textures/WeaponFX01.utx": None, "Textures/KlingonFX01.utx": None}
# Klingon Honor Guard's art is grimier and darker than NAB's arenas: as Unreal Gold's, metal toned down
KHG_TUNING = {"metal": {"spec": 0.45, "gloss": 32}}


def default_game():
    if os.environ.get("KHG_GAME_DIR"): return os.environ["KHG_GAME_DIR"]
    return os.path.expanduser("~/Games/KlingonHonorGuard")


def find_ci(folder, name):
    for f in os.listdir(folder):
        if f.lower() == name.lower(): return os.path.join(folder, f)
    return None


def utx_files(game):
    d = find_ci(game, "Textures")
    return {f[:-4].lower(): os.path.join(d, f) for f in os.listdir(d) if f.lower().endswith(".utx")}


def map_files(game):
    out = []
    for dp, _, fs in os.walk(find_ci(game, "Maps")):
        out += [os.path.join(dp, f) for f in fs if f.lower().endswith(".unr")]
    return sorted(out)


def full_name(p, im):
    parts = [im["name"]]; o = im["package"]
    while o < 0:
        x = p.imports[-o - 1]; parts.append(x["name"]); o = x["package"]
    return ".".join(reversed(parts))


def level_textures(game):
    """{lower name: (Package.Group.Name with the package spelled as its .utx file, utx path)} for every plain Texture a map
    imports from Textures/*.utx."""
    utx = utx_files(game); out = {}
    for f in map_files(game):
        try: p = uepkg.Package(f)
        except uepkg.PackageError as e: print(f"note: {os.path.basename(f)}: {e}", file=sys.stderr); continue
        for im in p.imports:
            if im["class_name"] != "Texture": continue
            n = full_name(p, im); pk = n.split(".")[0]
            if pk.lower() not in utx or EXCLUDE_PKG.search(pk) or n.count(".") < 1: continue
            path = utx[pk.lower()]; n = os.path.basename(path)[:-4] + n[len(pk):]
            out.setdefault(n.lower(), (n, path))
    return dict(sorted(out.items()))


def mesh_textures(game):
    """{lower name: (Package.Name with the run-time package name, package path)} for the MESH_PACKAGES' textures."""
    out = {}
    with tempfile.TemporaryDirectory() as tmp:
        for rel, runtime in MESH_PACKAGES.items():
            d, f = rel.split("/"); folder = find_ci(game, d); path = folder and find_ci(folder, f)
            if not path: continue
            pk = runtime or os.path.basename(path).rsplit(".", 1)[0]
            for t in sorted(export_package(path, tmp)):
                n = pk + "." + os.path.basename(export_package(path, tmp)[t]).rsplit(".", 1)[0]
                out.setdefault(n.lower(), (n, path))
    return dict(sorted(out.items()))


def read_list(path=LIST):
    out = {}
    if not os.path.exists(path): return out
    for l in open(path, encoding="utf-8"):
        l = l.split("#")[0].strip()
        if not l: continue
        t = l.split(); opts = {}
        for x in t[2:]:
            k, _, v = x.partition("="); opts[k.lower()] = v
        if t[1] not in CLASSES: sys.exit(f"{path}: unknown class {t[1]} for {t[0]}")
        out[t[0].lower()] = (t[1], opts)
    return out


def export_package(utx, tmp):
    sub = os.path.join(tmp, os.path.basename(utx)[:-4])
    if not os.path.isdir(sub):
        subprocess.run([sys.executable, "-I", *(["-B"] if sys.flags.dont_write_bytecode else []), os.path.join(root, "tools/uepkg_assets.py"), "export", utx, sub, "--kind", "Texture"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {f[:-4].lower(): os.path.join(sub, f) for f in os.listdir(sub)} if os.path.isdir(sub) else {}


def textures_with_images(game, only=None, meshes=False):
    tex = mesh_textures(game) if meshes else level_textures(game); bypkg = collections.defaultdict(list)
    for n, path in tex.values():
        if not only or only.lower() in n.lower(): bypkg[path].append(n)
    with tempfile.TemporaryDirectory() as tmp:
        for utx, names in sorted(bypkg.items()):
            files = export_package(utx, tmp)
            for n in names:
                f = files.get(n.split(".", 1)[1].lower())
                if not f: print(f"skip {n}: not exported (not 8-bit?)", file=sys.stderr); continue
                yield n, Image.open(f)
            shutil.rmtree(os.path.join(tmp, os.path.basename(utx)[:-4]), ignore_errors=True)


# --- identification fallback (as Unreal Gold's) ----------------------------------------------------------------------------------

def features(img):
    small = img.convert("RGB").resize((min(128, img.width), min(128, img.height)))
    a = np.asarray(small, np.float32) / 255; hsv = np.asarray(small.convert("HSV"), np.float32) / 255
    L = a @ mm.LUMA; h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    gx = nd.sobel(L, 1, mode="wrap"); gy = nd.sobel(L, 0, mode="wrap")
    jxx, jyy, jxy = (nd.gaussian_filter(x, 2, mode="wrap") for x in (gx * gx, gy * gy, gx * gy))
    coh = np.sqrt((jxx - jyy) ** 2 + 4 * jxy ** 2) / (jxx + jyy + 1e-6)
    hp = L - nd.gaussian_filter(L, 1.2, mode="wrap"); mid = L - nd.gaussian_filter(L, 6, mode="wrap")
    cs = s > 0.2; hc = np.cos(2 * np.pi * h); hs = np.sin(2 * np.pi * h)
    return [float(x) for x in (
        np.median(L), np.percentile(L, 95), np.percentile(L, 5), np.median(s), (hc * s).mean(), (hs * s).mean(),
        (cs & (h > 0.03) & (h < 0.14) & (v > 0.15)).mean(), (cs & (h > 0.18) & (h < 0.45)).mean(), (cs & (h > 0.5) & (h < 0.72)).mean(),
        np.median(np.abs(hp)), np.median(np.abs(mid)), np.median(coh), (L > 0.85).mean(), (L < 0.06).mean(), ((s > 0.6) & (v > 0.6)).mean(),
        np.std(L), np.mean(np.abs(gx) > np.abs(gy) * 2) - np.mean(np.abs(gy) > np.abs(gx) * 2))]


class Identifier:
    K = 9

    def __init__(self):
        path = FEATURES if os.path.exists(FEATURES) else FEATURES_UNREAL
        d = json.load(open(path))
        self.mu = np.array(d["mean"]); self.sd = np.array(d["sd"])
        self.cls = np.array([r[0] for r in d["rows"]])
        self.Z = (np.array([r[2:] for r in d["rows"]]) - self.mu) / self.sd
        c = np.array([(self.cls == k).sum() for k in CLASSES]) + 1.0; self.prior = np.log(c / c.sum())

    def __call__(self, img):
        z = (np.array(features(img)) - self.mu) / self.sd
        nn = np.argsort(((self.Z - z) ** 2).sum(1))[:self.K]
        votes = np.array([(self.cls[nn] == k).sum() for k in CLASSES]) + 0.5
        return CLASSES[int(np.argmax(np.log(votes / self.K) + self.prior))]


def train(game):
    listed = read_list(); rows = []
    for n, img in textures_with_images(game):
        if n.lower() in listed:
            rows.append([listed[n.lower()][0], ""] + [round(x, 5) for x in features(img)])
    X = np.array([r[2:] for r in rows])
    json.dump({"note": "colour/structure statistics of the listed Klingon Honor Guard level textures (gen_materials.py train): the identification fallback",
               "mean": X.mean(0).round(5).tolist(), "sd": (X.std(0) + 1e-9).round(5).tolist(), "rows": rows},
              open(FEATURES, "w"), separators=(",", ":"))
    print(f"{len(rows)} textures -> {FEATURES}")


def identify(listed, ident, name, img, mesh=False):
    if name.lower() in listed: return listed[name.lower()][0], listed[name.lower()][1], True
    if mesh: return "none", {}, False
    return ident(img), {}, False


# --- outputs --------------------------------------------------------------------------------------------------------------

def material(kind, opts, img):
    m = mm.preset(kind) if kind in mm.PRESETS else mm.preset("painted")
    for k, v in KHG_TUNING.get(kind, {}).items(): setattr(m, k, v)
    if kind == "stone":
        rough = mm.features(img)["rough"]; smooth = float(np.clip(1.0 - (rough - 0.017) / 0.04, 0.0, 1.0))
        m.spec, m.gloss = 0.08 + 0.40 * smooth, 12 + 32 * smooth
    for k in ("strength", "spec", "gloss", "metal"):
        if k in opts: setattr(m, k, float(opts[k]))
    if opts.get("mortar") == "light": m.mortar = True
    elif "mortar" in opts: sys.exit(f"mortar={opts['mortar']}: only mortar=light is known")
    return m


def safe(n):
    return "".join(c if (c.isalnum() or c == "_") else "_" for c in n)


def hd_pictures(work):
    """{texture name lower: <work>/recipe4/<id>.png} for every name of gen_hd.py's work folder that has its larger picture."""
    out = {}
    for r in json.load(open(os.path.join(work, "index.json"))):
        p = os.path.join(work, "recipe4", f"{r['id']:05d}.png")
        if os.path.exists(p):
            for n in r.get("names", [r["name"]]): out[n.lower()] = p
    return out


def generate(game, out, only=None, hd=None, hd_up=2):
    """hd: gen_hd.py's work folder: normal maps from the larger pictures at hd_up times the original's size (tools/gen_materials.py's
    hd_normal: scaled back to the old map's mean tilt); the reflection values are the same as without."""
    listed = read_list(); ident = Identifier(); hdp = hd_pictures(hd) if hd else {}
    if hd:
        import importlib.util
        spec = importlib.util.spec_from_file_location("root_gen_materials", os.path.join(root, "tools/gen_materials.py"))
        rootgm = importlib.util.module_from_spec(spec); spec.loader.exec_module(rootgm)
        print(f"larger pictures of {len(hdp)} textures ({hd}): normal maps from them at {hd_up}x")
    os.makedirs(out, exist_ok=True)
    for d in os.listdir(out):
        if d.startswith("NabNrm_"): shutil.rmtree(os.path.join(out, d))
    kinds = collections.Counter(); guessed = 0; per = collections.defaultdict(list)
    for name, img, mesh in itertools.chain(((n, i, False) for n, i in textures_with_images(game, only)),
                                           ((n, i, True) for n, i in textures_with_images(game, only, meshes=True))):
        kind, opts, seen = identify(listed, ident, name, img, mesh)
        kinds[kind] += 1; guessed += not seen
        if kind == "none" or img.width * img.height > 1024 * 1024 or min(img.width, img.height) < 4: continue
        m = material(kind, opts, img)
        up = 2 if img.width * img.height <= 128 * 128 else 1
        f = rootgm.hd_normal(img, m, hdp[name.lower()], hd_up) if name.lower() in hdp and not m.mortar else None
        nx, ny = f if f else mm.normal_field(img, m, up)
        pkg, rest = name.split(".", 1); group, leaf = (rest.rsplit(".", 1) if "." in rest else ("", rest))
        pdir = os.path.join(out, "NabNrm_" + pkg); os.makedirs(os.path.join(pdir, "Textures"), exist_ok=True)
        fn = safe(rest) + ".dds"
        bcn.write_dds(os.path.join(pdir, "Textures", fn), nx.shape[1], nx.shape[0], bcn.normal_mips(nx, ny, rgb=True))
        per[pkg].append((group, leaf, fn, m))
    for pkg, items in per.items():
        pk = "NabNrm_" + pkg; pdir = os.path.join(out, pk); os.makedirs(os.path.join(pdir, "Classes"), exist_ok=True)
        lines = [f"// GENERATED by tools/gen_materials.py from the player's Klingon Honor Guard: normal maps for {pkg}'s textures.",
                 "// Do not commit or distribute.", f"class {pk} extends Object;", ""]
        ints = ["[Materials]"]
        for group, leaf, fn, m in items:
            lines.append(f"#exec TEXTURE IMPORT NAME={leaf}" + (f" GROUP={group}" if group else "") + f" FILE=Textures\\{fn}")
            ints.append(f"{(group + '.') if group else ''}{leaf}={m.spec:.3f};{m.gloss:.1f};{m.metal:.2f};{m.kind}")
        open(os.path.join(pdir, "Classes", pk + ".uc"), "w", encoding="latin-1", newline="").write("\r\n".join(lines) + "\r\n")
        open(os.path.join(pdir, pk + ".int"), "w", encoding="latin-1", newline="").write("\r\n".join(ints) + "\r\n")
    print("classes:", dict(kinds.most_common()), f"({guessed} identified from statistics, the rest listed)")
    print(f"{sum(len(v) for v in per.values())} normal maps in {len(per)} packages -> {out}")
    return sorted(per)


def sheets(game, outdir, unlisted=False, meshes=False):
    """Contact sheets per package: each texture with its index, name and the class the list or the fallback gives it (a '?' after
    the class: from the fallback)."""
    listed = read_list(); ident = Identifier(); os.makedirs(outdir, exist_ok=True)
    cur = None; chunk = []
    def flush():
        if not chunk: return
        cols, T = 12, 112
        for s in range(0, len(chunk), 120):
            part = chunk[s:s + 120]
            im = Image.new("RGB", (cols * T, ((len(part) + cols - 1) // cols) * (T + 24)), (40, 40, 40)); dr = ImageDraw.Draw(im)
            for i, (n, img, k) in enumerate(part):
                x, y = (i % cols) * T, (i // cols) * (T + 24)
                im.paste(img.convert("RGB").resize((T - 2, T - 2)), (x, y))
                dr.text((x + 1, y + T - 1), f"{s + i} {n.split('.')[-1][:14]}", fill=(255, 255, 0))
                dr.text((x + 1, y + T + 10), k, fill=(120, 255, 120) if not k.endswith("?") else (255, 160, 120))
            im.save(os.path.join(outdir, f"{cur}_{s // 120}.png"))
        with open(os.path.join(outdir, f"{cur}.txt"), "w") as f: f.write("".join(f"{i}\t{n}\t{k}\n" for i, (n, _, k) in enumerate(chunk)))
    for n, img in textures_with_images(game, meshes=meshes):
        if unlisted and n.lower() in listed: continue
        pkg = n.split(".")[0]
        if pkg != cur: flush(); cur, chunk = pkg, []
        k, _, seen = identify(listed, ident, n, img)              # (for sheets the fallback guesses mesh skins too)
        chunk.append((n, img, k + ("" if seen else "?")))
    flush()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    cmds = {c: sub.add_parser(c) for c in ("list", "classes", "sheets", "train", "generate")}
    for c in cmds.values(): c.add_argument("--game", default=default_game())
    cmds["sheets"].add_argument("outdir"); cmds["sheets"].add_argument("--unlisted", action="store_true")
    for c in ("list", "sheets", "classes"): cmds[c].add_argument("--meshes", action="store_true")
    cmds["generate"].add_argument("--out", default=os.path.join(root, "build/khg/materials")); cmds["generate"].add_argument("--only"); cmds["generate"].add_argument("--hd", help="tools/gen_hd.py's work folder: normal maps from its larger pictures (recipe4), at 2x")
    a = ap.parse_args()
    if a.cmd == "list": print("\n".join(n for n, _ in (mesh_textures(a.game) if a.meshes else level_textures(a.game)).values()))
    elif a.cmd == "classes":
        listed = read_list(); ident = Identifier()
        for n, img in textures_with_images(a.game, meshes=a.meshes):
            k, _, seen = identify(listed, ident, n, img, a.meshes); print(f"{k:8}{' ' if seen else '?'} {n}")
    elif a.cmd == "sheets": sheets(a.game, a.outdir, a.unlisted, a.meshes)
    elif a.cmd == "train": train(a.game)
    else: generate(a.game, a.out, a.only, a.hd)


if __name__ == "__main__":
    main()
