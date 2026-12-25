package org.realgamers.khg;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.os.Bundle;
import android.text.InputType;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * The dedicated server's console: edit, save and load server profiles (ServerProfile), then start the server (EngineActivity in server
 * mode with the profile). Profiles: Load / Save / Save as / Delete in the app's storage; Export / Import as JSON files in
 * <data folder>/ServerProfiles/ (to edit or keep them on a PC). The profile last started is the one shown next time.
 *   adb shell am start -n org.realgamers.khg/.ServerSettingsActivity
 */
public class ServerSettingsActivity extends Activity {
    static final String PREF_LAST = "serverProfile";
    ServerProfile cur;
    Spinner profiles, gameType; TextView status;
    EditText serverName, shortName, adminName, adminEmail, motd1, motd2, motd3, motd4, adminPassword, gamePassword, maxPlayers, maxSpectators,
        customGame, fragLimit, timeLimit, initialBots, maps, mutators, packages, actors, port, webPort, clientRate, tickRate, urlOptions, extraIni;
    CheckBox shuffle, changeLevels, mpBots, publicServer, webAdmin;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        String last = getSharedPreferences(GameLayout.PREFS, MODE_PRIVATE).getString(PREF_LAST, null);
        cur = null;
        if (last != null) try { cur = ServerProfile.load(this, last); } catch (Exception e) { /* gone */ }
        if (cur == null) { cur = new ServerProfile(); try { if (ServerProfile.names(this).isEmpty()) cur.save(this); } catch (Exception e) { } }
        build(); show(cur);
    }

    // ---- layout ----
    LinearLayout col;
    TextView heading(String t) { TextView v = new TextView(this); v.setText(t); v.setTextSize(18); v.setPadding(0, 28, 0, 6); v.setTextColor(0xFFFFD83A); col.addView(v); return v; }
    void note(String t) { TextView v = new TextView(this); v.setText(t); v.setTextSize(12); v.setAlpha(0.75f); col.addView(v); }
    EditText field(String label, int type) {
        LinearLayout row = new LinearLayout(this); row.setOrientation(LinearLayout.HORIZONTAL);
        TextView l = new TextView(this); l.setText(label); l.setMinWidth(dp(190)); row.addView(l);
        EditText e = new EditText(this); e.setSingleLine(true); e.setInputType(type); row.addView(e, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        col.addView(row); return e;
    }
    EditText text(String label) { return field(label, InputType.TYPE_CLASS_TEXT); }
    EditText number(String label) { return field(label, InputType.TYPE_CLASS_NUMBER); }
    EditText password(String label) { return field(label, InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD); }
    EditText lines(String label, String hint) {
        TextView l = new TextView(this); l.setText(label); l.setPadding(0, 8, 0, 0); col.addView(l);
        EditText e = new EditText(this); e.setSingleLine(false); e.setMinLines(3); e.setHint(hint); e.setTypeface(android.graphics.Typeface.MONOSPACE);
        e.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS); col.addView(e); return e;
    }
    CheckBox check(String label) { CheckBox c = new CheckBox(this); c.setText(label); col.addView(c); return c; }
    Button button(ViewGroup parent, String t, View.OnClickListener l) { Button b = new Button(this); b.setText(t); b.setAllCaps(false); b.setOnClickListener(l); parent.addView(b); return b; }
    int dp(int v) { return (int) (v * getResources().getDisplayMetrics().density); }

    void build() {
        col = new LinearLayout(this); col.setOrientation(LinearLayout.VERTICAL); col.setPadding(dp(16), dp(12), dp(16), dp(24));
        TextView title = new TextView(this); title.setText("Dedicated server"); title.setTextSize(22); col.addView(title);
        note("Profiles keep every setting below. The server runs on this device; players join with its address (shown when it starts).");

        heading("Profile");
        profiles = new Spinner(this); col.addView(profiles); refreshProfiles();
        LinearLayout pr = new LinearLayout(this); pr.setOrientation(LinearLayout.HORIZONTAL); col.addView(pr);
        button(pr, "Load", v -> loadSelected()); button(pr, "Save", v -> save(cur.name)); button(pr, "Save as...", v -> saveAs());
        button(pr, "Delete", v -> deleteSelected());
        LinearLayout pr2 = new LinearLayout(this); pr2.setOrientation(LinearLayout.HORIZONTAL); col.addView(pr2);
        button(pr2, "Export to data folder", v -> exportCur()); button(pr2, "Import...", v -> importDialog());

        heading("Server");
        serverName = text("Server name"); shortName = text("Short name"); adminName = text("Admin name"); adminEmail = text("Admin e-mail");
        motd1 = text("Message of the day 1"); motd2 = text("Message of the day 2"); motd3 = text("Message of the day 3"); motd4 = text("Message of the day 4");

        heading("Access");
        adminPassword = password("Admin password"); gamePassword = password("Game password (empty: open)");
        maxPlayers = number("Max players"); maxSpectators = number("Max spectators");

        heading("Game");
        LinearLayout gr = new LinearLayout(this); gr.setOrientation(LinearLayout.HORIZONTAL);
        TextView gl = new TextView(this); gl.setText("Game type"); gl.setMinWidth(dp(190)); gr.addView(gl);
        gameType = new Spinner(this); List<String> gt = new ArrayList<>(); for (String[] g : ServerProfile.GAME_TYPES) gt.add(g[0]); gt.add("Other (class below)");
        gameType.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, gt)); gr.addView(gameType); col.addView(gr);
        customGame = text("Game class (Package.Class)");
        fragLimit = number("Frag limit (0: none)"); timeLimit = number("Time limit, minutes (0: none)"); initialBots = number("Bots");
        mpBots = check("Bots in multiplayer"); changeLevels = check("Change maps (cycle the map list)");

        heading("Maps");
        maps = lines("Map list, one per line, played in order (the first one starts)", "DmDeck16\nDmAriza");
        LinearLayout mr = new LinearLayout(this); mr.setOrientation(LinearLayout.HORIZONTAL); col.addView(mr);
        button(mr, "Add maps from the data folder...", v -> pickMaps());
        shuffle = check("Shuffle the map list");

        heading("Mutators and mods");
        mutators = lines("Mutators, one per line (Package.Class)", "MyMod.MyMutator");
        packages = lines("Server packages: sent to players' clients (mods' .u, skins), one per line", "MyMod");
        actors = lines("Server actors: started with the server (mod services), one per line", "MyMod.MyServerActor");
        note("A mod's files (System/*.u, *.int) must be in the data folder's System folder.");

        heading("Network");
        port = number("Game port"); publicServer = check("List on the Internet master servers"); webAdmin = check("Web admin");
        webPort = number("Web admin port"); clientRate = number("Max client rate (bytes/s)"); tickRate = number("Server tick rate (Hz)");

        heading("Advanced");
        urlOptions = text("Extra URL options (Key=Value?Key=Value)");
        extraIni = lines("Extra ini settings, one per line: [Section] Key=Value", "[UnrealShare.DeathMatchGame] bHardCoreMode=True");

        LinearLayout br = new LinearLayout(this); br.setOrientation(LinearLayout.HORIZONTAL); br.setPadding(0, dp(20), 0, 0); col.addView(br);
        Button start = button(br, "Save and start server", v -> start()); start.setTextSize(18);
        status = new TextView(this); status.setTextSize(12); col.addView(status);
        ScrollView sv = new ScrollView(this); sv.addView(col); setContentView(sv);
    }

    // ---- profile <-> form ----
    static String join(List<String> l) { return String.join("\n", l); }
    static List<String> split(EditText e) { List<String> out = new ArrayList<>(); for (String s : e.getText().toString().split("\n")) if (!s.trim().isEmpty()) out.add(s.trim()); return out; }
    static int num(EditText e, int def) { try { return Integer.parseInt(e.getText().toString().trim()); } catch (Exception x) { return def; } }

    void show(ServerProfile p) {
        serverName.setText(p.serverName); shortName.setText(p.shortName); adminName.setText(p.adminName); adminEmail.setText(p.adminEmail);
        motd1.setText(p.motd1); motd2.setText(p.motd2); motd3.setText(p.motd3); motd4.setText(p.motd4);
        adminPassword.setText(p.adminPassword); gamePassword.setText(p.gamePassword);
        maxPlayers.setText(String.valueOf(p.maxPlayers)); maxSpectators.setText(String.valueOf(p.maxSpectators));
        int g = ServerProfile.GAME_TYPES.length; for (int i = 0; i < ServerProfile.GAME_TYPES.length; i++) if (ServerProfile.GAME_TYPES[i][1].equalsIgnoreCase(p.gameType)) g = i;
        gameType.setSelection(g); customGame.setText(g == ServerProfile.GAME_TYPES.length ? p.gameType : "");
        fragLimit.setText(String.valueOf(p.fragLimit)); timeLimit.setText(String.valueOf(p.timeLimit)); initialBots.setText(String.valueOf(p.initialBots));
        mpBots.setChecked(p.multiplayerBots); changeLevels.setChecked(p.changeLevels);
        maps.setText(join(p.maps)); shuffle.setChecked(p.shuffleMaps);
        mutators.setText(join(p.mutators)); packages.setText(join(p.serverPackages)); actors.setText(join(p.serverActors));
        port.setText(String.valueOf(p.port)); publicServer.setChecked(p.publicServer); webAdmin.setChecked(p.webAdmin); webPort.setText(String.valueOf(p.webAdminPort));
        clientRate.setText(String.valueOf(p.maxClientRate)); tickRate.setText(String.valueOf(p.tickRate));
        urlOptions.setText(p.urlOptions); extraIni.setText(join(p.extraIni));
        setTitle("Dedicated server: " + p.name); selectProfile(p.name);
    }

    ServerProfile read(String name) {
        ServerProfile p = new ServerProfile(); p.name = name;
        p.serverName = serverName.getText().toString().trim(); p.shortName = shortName.getText().toString().trim();
        p.adminName = adminName.getText().toString().trim(); p.adminEmail = adminEmail.getText().toString().trim();
        p.motd1 = motd1.getText().toString(); p.motd2 = motd2.getText().toString(); p.motd3 = motd3.getText().toString(); p.motd4 = motd4.getText().toString();
        p.adminPassword = adminPassword.getText().toString(); p.gamePassword = gamePassword.getText().toString();
        p.maxPlayers = num(maxPlayers, 16); p.maxSpectators = num(maxSpectators, 2);
        int g = gameType.getSelectedItemPosition();
        p.gameType = g < ServerProfile.GAME_TYPES.length ? ServerProfile.GAME_TYPES[g][1] : customGame.getText().toString().trim();
        if (p.gameType.isEmpty()) p.gameType = ServerProfile.GAME_TYPES[0][1];
        p.fragLimit = num(fragLimit, 0); p.timeLimit = num(timeLimit, 0); p.initialBots = num(initialBots, 0);
        p.multiplayerBots = mpBots.isChecked(); p.changeLevels = changeLevels.isChecked();
        p.maps = new ArrayList<>(); for (String m : split(maps)) p.maps.add(ServerProfile.mapName(m)); p.shuffleMaps = shuffle.isChecked();
        p.mutators = split(mutators); p.serverPackages = split(packages); p.serverActors = split(actors);
        p.port = num(port, 7777); p.publicServer = publicServer.isChecked(); p.webAdmin = webAdmin.isChecked(); p.webAdminPort = num(webPort, 5080);
        p.maxClientRate = num(clientRate, 20000); p.tickRate = num(tickRate, 20);
        p.urlOptions = urlOptions.getText().toString().trim(); p.extraIni = split(extraIni);
        return p;
    }

    // ---- profile actions ----
    void say(String s) { status.setText(s); Toast.makeText(this, s, Toast.LENGTH_SHORT).show(); }
    void refreshProfiles() { profiles.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, ServerProfile.names(this))); }
    void selectProfile(String n) { @SuppressWarnings("unchecked") ArrayAdapter<String> a = (ArrayAdapter<String>) profiles.getAdapter(); if (a != null) { int i = a.getPosition(n); if (i >= 0) profiles.setSelection(i); } }
    String selected() { Object o = profiles.getSelectedItem(); return o == null ? null : o.toString(); }

    boolean save(String name) {
        try { cur = read(name); cur.save(this); refreshProfiles(); selectProfile(name); setTitle("Dedicated server: " + name); say("saved profile \"" + name + "\""); return true; }
        catch (Exception e) { say("could not save: " + e); return false; }
    }
    void saveAs() {
        EditText e = new EditText(this); e.setSingleLine(true); e.setText(cur.name);
        new AlertDialog.Builder(this).setTitle("Save profile as").setView(e).setNegativeButton("Cancel", null)
            .setPositiveButton("Save", (d, w) -> { String n = e.getText().toString().trim(); if (!n.isEmpty()) save(n); }).show();
    }
    void loadSelected() {
        String n = selected(); if (n == null) return;
        try { cur = ServerProfile.load(this, n); show(cur); say("loaded profile \"" + n + "\""); } catch (Exception e) { say("could not load " + n + ": " + e); }
    }
    void deleteSelected() {
        String n = selected(); if (n == null) return;
        new AlertDialog.Builder(this).setTitle("Delete profile \"" + n + "\"?").setNegativeButton("Cancel", null)
            .setPositiveButton("Delete", (d, w) -> { ServerProfile.delete(this, n); refreshProfiles(); say("deleted profile \"" + n + "\""); }).show();
    }
    void exportCur() {
        try {
            ServerProfile p = read(cur.name); File dir = ServerProfile.exportDir(this); dir.mkdirs();
            File f = new File(dir, ServerProfile.fileName(p.name)); p.write(f); say("exported to " + f);
        } catch (Exception e) { say("could not export: " + e); }
    }
    void importDialog() {
        File[] fs = ServerProfile.exportDir(this).listFiles((d, n) -> n.endsWith(".json"));
        if (fs == null || fs.length == 0) { say("no profiles in " + ServerProfile.exportDir(this)); return; }
        Arrays.sort(fs); String[] names = new String[fs.length]; for (int i = 0; i < fs.length; i++) names[i] = fs[i].getName();
        new AlertDialog.Builder(this).setTitle("Import from " + ServerProfile.exportDir(this)).setItems(names, (d, w) -> {
            try { ServerProfile p = ServerProfile.load(fs[w]); p.save(this); cur = p; refreshProfiles(); show(p); say("imported profile \"" + p.name + "\""); }
            catch (Exception e) { say("could not import " + names[w] + ": " + e); }
        }).show();
    }

    /** Maps in the data folder (Maps and Maps/UPak: Return to Na Pali), to add to the list. */
    void pickMaps() {
        List<String> found = new ArrayList<>(); File root = GameLayout.dataRoot(this);
        for (String d : new String[]{"Maps", "Maps/UPak"}) { File[] fs = new File(root, d).listFiles((x, n) -> n.toLowerCase().endsWith(".unr")); if (fs != null) for (File f : fs) found.add(ServerProfile.mapName(f.getName())); }
        if (found.isEmpty()) { say("no maps found in " + new File(root, "Maps")); return; }
        java.util.Collections.sort(found, String.CASE_INSENSITIVE_ORDER);
        String[] items = found.toArray(new String[0]); boolean[] on = new boolean[items.length];
        new AlertDialog.Builder(this).setTitle("Add maps").setMultiChoiceItems(items, on, (d, w, c) -> on[w] = c).setNegativeButton("Cancel", null)
            .setPositiveButton("Add", (d, w) -> {
                List<String> l = split(maps); for (int i = 0; i < items.length; i++) if (on[i] && !l.contains(items[i])) l.add(items[i]);
                maps.setText(join(l));
            }).show();
    }

    void start() {
        if (!save(cur.name)) return;
        getSharedPreferences(GameLayout.PREFS, MODE_PRIVATE).edit().putString(PREF_LAST, cur.name).apply();
        startActivity(new Intent(this, EngineActivity.class).putExtra("mode", "server").putExtra("profile", cur.name));
    }
}
