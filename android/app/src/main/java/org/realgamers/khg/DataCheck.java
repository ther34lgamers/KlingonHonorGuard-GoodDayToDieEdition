package org.realgamers.khg;

import android.content.Context;
import android.os.Build;
import android.os.Environment;
import java.io.*;
import java.util.*;

/** Checks the player's data folder against assets/expected-data.txt (relative path and size of every file a data folder needs; size -1: made by the player's PC, any size). */
public final class DataCheck {
    public int expected, present, wrongSize;
    public final List<String> missing = new ArrayList<>(), sizeDiffers = new ArrayList<>();
    public boolean dataRootExists, accessOk;

    public boolean required() { return dataRootExists && accessOk && missing.isEmpty(); }

    /** True if `root` is outside the app's own storage and the app does not (yet) hold "All files access". */
    public static boolean needsAllFilesAccess(Context c, File root) {
        String p = root.getAbsolutePath();
        boolean own = p.startsWith(c.getFilesDir().getAbsolutePath()) || p.contains("/Android/data/" + c.getPackageName());
        return !own && Build.VERSION.SDK_INT >= 30 && !Environment.isExternalStorageManager();
    }

    public static DataCheck run(Context c, File root) {
        DataCheck r = new DataCheck();
        r.dataRootExists = root.isDirectory(); r.accessOk = !needsAllFilesAccess(c, root);
        if (!r.dataRootExists || !r.accessOk) return r;
        try (BufferedReader in = new BufferedReader(new InputStreamReader(c.getAssets().open("expected-data.txt")))) {
            String l;
            while ((l = in.readLine()) != null) {
                int t = l.indexOf('\t'); if (t < 0) continue;
                long size = Long.parseLong(l.substring(0, t)); String rel = l.substring(t + 1);
                r.expected++;
                File f = new File(root, rel);
                if (!f.isFile()) r.missing.add(rel);
                else { r.present++; if (size >= 0 && f.length() != size) { r.wrongSize++; r.sizeDiffers.add(rel); } }
            }
        } catch (IOException e) { r.missing.add("(expected-data.txt unreadable: " + e + ")"); }
        return r;
    }

    public String summary() {
        if (!dataRootExists) return "Data folder does not exist.";
        if (!accessOk) return "The app needs \"All files access\" to read this folder.";
        StringBuilder b = new StringBuilder(present + " of " + expected + " expected files present");
        if (wrongSize > 0) b.append(", ").append(wrongSize).append(" with a different size (different patch level?)");
        if (!missing.isEmpty()) { b.append(". Missing ").append(missing.size()).append(", e.g. "); for (int i = 0; i < Math.min(5, missing.size()); i++) b.append(i > 0 ? ", " : "").append(missing.get(i)); }
        return b.toString();
    }
}
