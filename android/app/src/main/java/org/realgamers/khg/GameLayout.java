package org.realgamers.khg;

import android.content.Context;
import android.content.SharedPreferences;
import android.system.Os;
import java.io.*;
import java.nio.file.Files;
import java.util.*;

/**
 * Builds the folder tree OldUnreal 227k expects for Klingon Honor Guard, in the app's private storage, from (a) the APK (227k's ARM64 engine, NabGpuDrv, glibc and
 * libraries as extracted native libraries) and (b) the Klingon Honor Guard data folder made on a PC (scripts/android-data.sh)
 * (System, Maps, Textures, Sounds; SystemLocalized, Help, Music, Videos when present), chosen on the setup screen.
 *
 *   files/glibc              symlinks: libc.so.6 ... -> native library folder     (the loader's --library-path)
 *   files/gconv              glibc charset converters                            (GCONV_PATH)
 *   files/game/SystemARM64   engine modules + executables (symlinks); the engine's working folder; the .int files that put the app's
 *                            renderers in the game's Video Driver list (227 also reads *.int from its working folder)
 *   files/game/System64      (empty: 227's ini also searches ../System64/*.u)
 *   files/game/{System,Maps,Textures,Sounds,Music,...}   symlinks into the player's folder
 * The ini files live in files/config (EngineActivity), logs and saves under files/home/.Unreal (the engine's user folder).
 */
public final class GameLayout {
    public static final String PREFS = "khg", KEY_DATA = "dataDir", DEFAULT_SHARED = "/sdcard/KlingonHonorGuard";
    public static final String[] DATA_DIRS = {"System", "Maps", "Textures", "Sounds"}, OPTIONAL_DIRS = {"SystemLocalized", "Help", "Music", "Videos", "HDTextures"};

    public static File dataRoot(Context c) {
        SharedPreferences p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        return new File(p.getString(KEY_DATA, DEFAULT_SHARED));
    }
    public static void setDataRoot(Context c, String path) { c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY_DATA, path).apply(); }

    static void clearDir(File d) { File[] fs = d.listFiles(); if (fs != null) for (File f : fs) f.delete(); }
    static void link(File target, File link) throws Exception {
        if (link.exists() || Files.isSymbolicLink(link.toPath())) link.delete();
        Os.symlink(target.getPath(), link.getPath());
    }
    static void copy(InputStream in, File d) throws IOException {
        try (InputStream i = in; OutputStream out = new FileOutputStream(d)) { byte[] buf = new byte[65536]; int k; while ((k = i.read(buf)) > 0) out.write(buf, 0, k); }
    }

    public static File game(Context c) { return new File(c.getFilesDir(), "game"); }
    public static File sysArm(Context c) { return new File(game(c), "SystemARM64"); }      // (the x86_64 engine lives there too)

    /** The installer extracted the x86_64 libraries (ChromeOS on Intel/AMD, the x86_64 emulator), not the arm64 ones. */
    public static boolean x86(Context c) { return c.getApplicationInfo().nativeLibraryDir.endsWith("x86_64"); }
    /** An engine executable's name for this ABI: unreal-bin -> unreal-bin-arm64 or unreal-bin-amd64. */
    public static String exe(Context c, String base) { return base + (x86(c) ? "-amd64" : "-arm64"); }

    static void writeInt(File f, String cls, String section, String caption) throws IOException {
        String t = "[Public]\r\nObject=(Name=" + cls + ",Class=Class,MetaClass=Engine.RenderDevice)\r\n"
            + "Preferences=(Caption=\"" + caption + "\",Parent=\"Rendering\",Class=" + cls + ",Immediate=True)\r\n\r\n[" + section + "]\r\nClassCaption=\"" + caption + "\"\r\n";
        try (OutputStream o = new FileOutputStream(f)) { o.write(t.getBytes("UTF-8")); }
    }

    /** The larger textures (docs/HD_TEXTURES.md), a folder HDTextures of packages named as the install's: 227 takes a package from the
     *  first of its Paths that has it and an .int from the last of its LangPaths. Without the folder the lines go. */
    static boolean hdPaths(Context c, IniFile ini) {
        boolean on = new File(game(c), "HDTextures").isDirectory();
        for (String key : new String[]{"Paths", "LangPaths"}) {
            List<String> v = ini.getAll("Core.System", key); if (v.isEmpty()) continue;
            v.removeIf(p -> p.replace('\\', '/').startsWith("../HDTextures/"));
            if (on && key.equals("Paths")) { v.add(0, "../HDTextures/*.utx"); v.add(0, "../HDTextures/*.u"); }
            else if (on) v.add("../HDTextures/*.<lang>");
            ini.setList("Core.System", key, v);
        }
        return on;
    }

    /** Save (KHG.ini: SavePath=../Save): the saved games live in the data folder, so they stay when the app is reinstalled or
     *  changes signature; the saves of an app that kept them in files/game/Save are copied there first (no overwrite). SaveDoor
     *  calls it too, before the first start. True when files/game/Save leads to the data folder. */
    static boolean linkSaves(File data, File game, List<String> notes) throws Exception {
        File save = new File(data, "Save"), gsave = new File(game, "Save");
        save.mkdirs();
        if (save.isDirectory()) {
            if (gsave.isDirectory() && !Files.isSymbolicLink(gsave.toPath())) {
                File[] old = gsave.listFiles(); int moved = 0;
                if (old != null) for (File f : old) {
                    File t = new File(save, f.getName());
                    try { if (!t.exists()) { Files.copy(f.toPath(), t.toPath()); moved++; } f.delete(); }
                    catch (IOException e) { notes.add("save not moved: " + f + " (" + e.getMessage() + ")"); }
                }
                if (gsave.delete() && moved > 0) notes.add("saves: " + moved + " moved to " + save);
            }
            if (!gsave.isDirectory() || Files.isSymbolicLink(gsave.toPath())) { link(save, gsave); return true; }
        } else notes.add("cannot create " + save + ": saved games stay in the app");
        return false;
    }

    /** Returns human-readable notes; throws only for hard errors. */
    public static List<String> prepare(Context c, File data) throws Exception {
        List<String> notes = new ArrayList<>();
        File nat = new File(c.getApplicationInfo().nativeLibraryDir), files = c.getFilesDir();
        File glibc = new File(files, "glibc"), gconv = new File(files, "gconv"), game = game(c), sys = sysArm(c), home = new File(files, "home");
        for (File d : new File[]{glibc, gconv, sys, new File(game, "System64"), home}) d.mkdirs();
        clearDir(glibc); clearDir(gconv); clearDir(sys);
        try (BufferedReader r = new BufferedReader(new InputStreamReader(c.getAssets().open(x86(c) ? "ue-payload-x86_64.txt" : "ue-payload.txt")))) {
            String l; int n = 0;
            while ((l = r.readLine()) != null) {
                String[] p = l.trim().split("\\s+"); if (p.length != 3) continue;
                link(new File(nat, p[1]), new File(p[0].equals("lib") ? glibc : p[0].equals("mod") ? sys : gconv, p[2])); n++;
            }
            notes.add("payload: " + n + " files linked");
        }
        copy(c.getAssets().open("gconv-modules"), new File(gconv, "gconv-modules"));
        new File(sys, "Screenshots").mkdirs();                                                // 227 does not create it ("shot")
        int linked = 0;
        for (String d : DATA_DIRS) {
            File src = new File(data, d), dst = new File(game, d);
            if (src.isDirectory()) { link(src, dst); linked++; } else { dst.delete(); notes.add("missing data folder: " + src); }
        }
        for (String d : OPTIONAL_DIRS) {
            File src = new File(data, d), dst = new File(game, d);
            if (src.isDirectory()) { link(src, dst); linked++; } else dst.delete();
        }
        if (linkSaves(data, game, notes)) linked++;
        notes.add("data: " + linked + " folders linked from " + data);
        // The renderers the app runs, in the game's own list (Preferences > Video > Video Driver): NabGpuDrv has no .int of its own;
        // SoftDrv's ships with 227 (SystemLocalized/int), written here only when the player's data lacks it.
        writeInt(new File(sys, "NabGpuDrv.int"), "NabGpuDrv.NabGpuRenderDevice", "NabGpuRenderDevice", "GPU Rendering (NabGpuDrv)");
        // AXOpenGLDrv: the GPU renderer with per-pixel lighting (docs/RENDERERS.md); choosing it starts the game again in a new process
        writeInt(new File(sys, "AXOpenGLDrv.int"), "AXOpenGLDrv.NabGpuRenderDevice", "NabGpuRenderDevice", "GPU Rendering with pixel lighting (AXOpenGLDrv)");
        if (!new File(data, "SystemLocalized/int/SoftDrv.int").exists()) writeInt(new File(sys, "SoftDrv.int"), "SoftDrv.SoftwareRenderDevice", "SoftwareRenderDevice", "Software Rendering");
        return notes;
    }
}
