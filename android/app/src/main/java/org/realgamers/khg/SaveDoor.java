package org.realgamers.khg;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.os.ParcelFileDescriptor;
import java.io.File;
import java.io.FileNotFoundException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

/**
 * Cloud saves in RecompLauncher. The saved games are in the player's data folder, which can be anywhere (an SD card too), so the
 * launcher cannot know the place from a profile; it asks this provider for them ("save door", version 1:
 * https://github.com/elripalda/RecompLauncher/blob/main/docs/DEVELOPERS.md). Written for this app against that interface:
 * RecompLauncher's own RecompSaveDoor.java is GPL-3, which this app's license and OldUnreal's engine in the APK do not go with.
 *
 * Only RecompLauncher is answered (package name, vouched for by Android, and signing certificate). It sees one place, "saves" in
 * recomplauncher.json:
 *   0/<name>.usa      the saved games, where the engine keeps them (GameLayout.linkSaves)
 * Only .usa files: the folder is the player's, and a restore takes away every listed file the backup does not have.
 * When the folder cannot be read (card out, no file access) the answer is an error, never an empty list: that would mean "no saves".
 * A file is written as <name>.rl-part and then moved over the old one, so the game never reads half a save.
 */
public final class SaveDoor extends ContentProvider {
    static final String LAUNCHER = "com.recomplauncher.app", PART = ".rl-part", EXT = ".usa";
    /** SHA-256 of the certificate RecompLauncher's releases are signed with (from its docs/android). */
    static final String CERT = "d8da33070e8d7a714ec7fc5af25bec00656410276c8b9b9d7d13e7996cace3c5";
    static final int MOST = 4000;                                   // more files than this is an error, not a short list

    private void check() {
        String who = getCallingPackage(); byte[] cert = new byte[32];
        for (int i = 0; i < 32; i++) cert[i] = (byte) Integer.parseInt(CERT.substring(2 * i, 2 * i + 2), 16);
        if (!LAUNCHER.equals(who) || !getContext().getPackageManager().hasSigningCertificate(who, cert, PackageManager.CERT_INPUT_SHA256))
            throw new SecurityException("for RecompLauncher only");
    }

    /** The folder the engine's next start saves in, or null when it cannot be reached now. */
    private synchronized File saves() {
        Context c = getContext(); File data = GameLayout.dataRoot(c), game = GameLayout.game(c), priv = new File(game, "Save"), pub = new File(data, "Save");
        if (data.list() == null) return null;
        if (!linked(priv, pub)) { game.mkdirs(); try { GameLayout.linkSaves(data, game, new ArrayList<>()); } catch (Exception e) { return null; } }     // before the first start, or after another folder was chosen
        File dir = linked(priv, pub) ? pub : priv;                  // (a data folder that cannot be written: the saves stay in the app)
        if (dir == priv && Files.isSymbolicLink(priv.toPath())) return null;
        return dir.list() == null ? null : dir;
    }
    private static boolean linked(File link, File target) {
        try { return Files.isSymbolicLink(link.toPath()) && Files.readSymbolicLink(link.toPath()).toString().equals(target.getPath()); } catch (Exception e) { return false; }
    }

    static boolean isSave(File f) { return f.getName().toLowerCase(Locale.ROOT).endsWith(EXT) && Files.isRegularFile(f.toPath(), LinkOption.NOFOLLOW_LINKS); }

    /** The file a path of the launcher's means ({"0", "Save1.usa"}), or null when it is not one of ours. */
    static File resolve(File saves, List<String> path) {
        if (saves == null || path.size() != 2 || !path.get(0).equals("0")) return null;
        String name = path.get(1), n = name.toLowerCase(Locale.ROOT);
        if (n.endsWith(PART)) n = n.substring(0, n.length() - PART.length());
        if (!n.endsWith(EXT) || name.indexOf('/') >= 0 || name.indexOf('\\') >= 0 || name.indexOf('\0') >= 0) return null;
        File f = new File(saves, name);
        return Files.isSymbolicLink(f.toPath()) ? null : f;
    }
    private File resolve(String path) { return path == null ? null : resolve(saves(), Arrays.asList(path.split("/", -1))); }

    @Override public Bundle call(String method, String arg, Bundle extras) {
        check();
        Bundle out = new Bundle();
        switch (method) {
            case "info": out.putInt("version", 1); out.putInt("places", 1); return out;
            case "list": return list(out);
            case "move": {
                File f = resolve(arg), to = resolve(extras == null ? null : extras.getString("to"));
                out.putBoolean("ok", f != null && to != null && f.getName().endsWith(PART) && !to.getName().endsWith(PART) && f.isFile() && f.renameTo(to));
                return out;
            }
            case "delete": { File f = resolve(arg); out.putBoolean("ok", f != null && f.isFile() && f.delete()); return out; }
            default: return null;
        }
    }

    private Bundle list(Bundle out) {
        File dir = saves(); File[] fs = dir == null ? null : dir.listFiles();
        if (fs == null) { out.putString("error", "Klingon Honor Guard can't reach its data folder. Start the game once and check the folder."); return out; }
        List<File> files = new ArrayList<>(); for (File f : fs) if (isSave(f)) files.add(f);
        if (files.size() > MOST) { out.putString("error", "Too many saved games"); return out; }
        String[] names = new String[files.size()]; long[] sizes = new long[names.length], times = new long[names.length];
        for (int i = 0; i < names.length; i++) { File f = files.get(i); names[i] = "0/" + f.getName(); sizes[i] = f.length(); times[i] = f.lastModified(); }
        out.putStringArray("files", names); out.putLongArray("sizes", sizes); out.putLongArray("times", times);
        return out;
    }

    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        check();
        File f = resolve(saves(), uri.getPathSegments());
        if (f == null) throw new FileNotFoundException("not a save, or the data folder cannot be reached");
        if (mode.equals("r")) return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY);
        if (!f.getName().endsWith(PART)) throw new FileNotFoundException("written as " + PART + " first");
        return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_WRITE_ONLY | ParcelFileDescriptor.MODE_CREATE | ParcelFileDescriptor.MODE_TRUNCATE);
    }

    // the rest of a ContentProvider: nothing here
    @Override public boolean onCreate() { return true; }
    @Override public String getType(Uri uri) { return null; }
    @Override public Cursor query(Uri uri, String[] projection, String selection, String[] args, String order) { check(); return null; }
    @Override public Uri insert(Uri uri, ContentValues values) { check(); return null; }
    @Override public int update(Uri uri, ContentValues values, String selection, String[] args) { check(); return 0; }
    @Override public int delete(Uri uri, String selection, String[] args) { check(); return 0; }
}
