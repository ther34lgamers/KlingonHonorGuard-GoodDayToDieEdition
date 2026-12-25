package org.realgamers.khg;

import android.content.Context;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * A dedicated-server configuration profile (the server console, ServerSettingsActivity): the common Unreal 227 server settings, a map
 * list, mutators and mods. Profiles are JSON files in files/config/server-profiles/<name>.json; Export/Import copy them to and from
 * <data folder>/ServerProfiles/ (editable on a PC). At each start EngineActivity rebuilds the server's ini from 227's template and
 * applies the profile (apply), so a profile alone decides the server, and starts "server <url()>".
 *
 * Where each setting goes in 227's ini (config classes in the 227 SDK):
 *   [Engine.GameReplicationInfo]  ServerName ShortName AdminName AdminEmail ShowMOTD MOTDLine1-4
 *   [Engine.GameInfo]             AdminPassword GamePassword MaxPlayers MaxSpectators
 *   [Klingons.DeathMatchGame]     FragLimit TimeLimit InitialBots bMultiPlayerBots bChangeLevels (TeamGame's too: globalconfig)
 *   [Klingons.KlingonMapListDM]   Maps[0..31] (the game's fixed map list) bShuffleMaps      (the deathmatch and team map cycle)
 *   [Engine.GameEngine]           ServerActors, ServerPackages (one line each): the template's plus the profile's mods; the Internet
 *                                 listing is the template's UBrowser.UBrowserUplink actor, left out for a LAN-only server
 *   [UWebAdmin.WebAdminManager]   bEnabled; [UWebAdmin.WebServer] ListenPort         (the web admin)
 *   [IpDrv.TcpNetDriver]          MaxClientRate NetServerMaxTickRate
 *   [URL]                         Port
 *   extra ini lines               "[Section] Key=Value", one per line, for anything else (a repeated key adds a line)
 * The URL: <first map>?game=<game class>?mutator=<A>,<B>[?<extra options>].
 */
final class ServerProfile {
    static final String[][] GAME_TYPES = {
        {"Deathmatch", "Klingons.DeathMatchGame"}, {"Team deathmatch", "Klingons.TeamGame"}, {"Cooperative", "Klingons.CoopGame"}};

    String name = "Default";
    String serverName = "Klingon Honor Guard server", shortName = "", adminName = "", adminEmail = "";
    String motd1 = "", motd2 = "", motd3 = "", motd4 = "";
    String adminPassword = "", gamePassword = "";
    int maxPlayers = 16, maxSpectators = 2;
    String gameType = "Klingons.DeathMatchGame";
    List<String> maps = new ArrayList<>(Arrays.asList("DR01", "DR02", "DR03", "DR04", "DR05", "DR06", "DR07", "DR08", "DR09", "DR10", "DR11", "DR12"));
    boolean shuffleMaps = false, changeLevels = true;
    int fragLimit = 30, timeLimit = 0, initialBots = 0; boolean multiplayerBots = false;
    List<String> mutators = new ArrayList<>(), serverPackages = new ArrayList<>(), serverActors = new ArrayList<>();
    int port = 7777; boolean publicServer = false;
    boolean webAdmin = false; int webAdminPort = 5080;
    int maxClientRate = 20000, tickRate = 20;
    String urlOptions = "";
    List<String> extraIni = new ArrayList<>();

    // ---- storage ----
    static File dir(Context c) { return new File(EngineActivity.configDir(c), "server-profiles"); }
    static File exportDir(Context c) { return new File(GameLayout.dataRoot(c), "ServerProfiles"); }
    static String fileName(String name) { return name.replaceAll("[^A-Za-z0-9 ._-]", "_").trim() + ".json"; }

    static List<String> names(Context c) {
        List<String> out = new ArrayList<>(); File[] fs = dir(c).listFiles();
        if (fs != null) for (File f : fs) if (f.getName().endsWith(".json")) try { out.add(load(f).name); } catch (Exception e) { /* skip a broken file */ }
        Collections.sort(out, String.CASE_INSENSITIVE_ORDER);
        return out;
    }
    static ServerProfile load(Context c, String name) throws IOException, JSONException { return load(new File(dir(c), fileName(name))); }
    static ServerProfile load(File f) throws IOException, JSONException { return fromJson(new JSONObject(new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8))); }
    void save(Context c) throws IOException, JSONException { dir(c).mkdirs(); write(new File(dir(c), fileName(name))); }
    void write(File f) throws IOException, JSONException {
        File tmp = new File(f.getPath() + ".tmp");
        try (OutputStream o = new FileOutputStream(tmp)) { o.write(toJson().toString(2).getBytes(StandardCharsets.UTF_8)); }
        if (!tmp.renameTo(f)) throw new IOException("cannot write " + f);
    }
    static boolean delete(Context c, String name) { return new File(dir(c), fileName(name)).delete(); }

    // ---- JSON ----
    static JSONArray arr(List<String> l) { JSONArray a = new JSONArray(); for (String s : l) a.put(s); return a; }
    static List<String> list(JSONObject o, String k, List<String> def) {
        JSONArray a = o.optJSONArray(k); if (a == null) return def;
        List<String> out = new ArrayList<>(); for (int i = 0; i < a.length(); i++) { String s = a.optString(i, "").trim(); if (!s.isEmpty()) out.add(s); }
        return out;
    }
    JSONObject toJson() throws JSONException {
        JSONObject o = new JSONObject();
        o.put("name", name).put("serverName", serverName).put("shortName", shortName).put("adminName", adminName).put("adminEmail", adminEmail);
        o.put("motd", arr(Arrays.asList(motd1, motd2, motd3, motd4)));
        o.put("adminPassword", adminPassword).put("gamePassword", gamePassword).put("maxPlayers", maxPlayers).put("maxSpectators", maxSpectators);
        o.put("gameType", gameType).put("maps", arr(maps)).put("shuffleMaps", shuffleMaps).put("changeLevels", changeLevels);
        o.put("fragLimit", fragLimit).put("timeLimit", timeLimit).put("initialBots", initialBots).put("multiplayerBots", multiplayerBots);
        o.put("mutators", arr(mutators)).put("serverPackages", arr(serverPackages)).put("serverActors", arr(serverActors));
        o.put("port", port).put("publicServer", publicServer).put("webAdmin", webAdmin).put("webAdminPort", webAdminPort);
        o.put("maxClientRate", maxClientRate).put("tickRate", tickRate).put("urlOptions", urlOptions).put("extraIni", arr(extraIni));
        return o;
    }
    static ServerProfile fromJson(JSONObject o) {
        ServerProfile p = new ServerProfile();
        p.name = o.optString("name", p.name); p.serverName = o.optString("serverName", p.serverName); p.shortName = o.optString("shortName", "");
        p.adminName = o.optString("adminName", ""); p.adminEmail = o.optString("adminEmail", "");
        List<String> m = list(o, "motd", new ArrayList<>()); while (m.size() < 4) m.add("");
        p.motd1 = m.get(0); p.motd2 = m.get(1); p.motd3 = m.get(2); p.motd4 = m.get(3);
        p.adminPassword = o.optString("adminPassword", ""); p.gamePassword = o.optString("gamePassword", "");
        p.maxPlayers = o.optInt("maxPlayers", p.maxPlayers); p.maxSpectators = o.optInt("maxSpectators", p.maxSpectators);
        p.gameType = o.optString("gameType", p.gameType); p.maps = list(o, "maps", p.maps);
        p.shuffleMaps = o.optBoolean("shuffleMaps", false); p.changeLevels = o.optBoolean("changeLevels", true);
        p.fragLimit = o.optInt("fragLimit", p.fragLimit); p.timeLimit = o.optInt("timeLimit", 0); p.initialBots = o.optInt("initialBots", 0);
        p.multiplayerBots = o.optBoolean("multiplayerBots", false);
        p.mutators = list(o, "mutators", p.mutators); p.serverPackages = list(o, "serverPackages", p.serverPackages); p.serverActors = list(o, "serverActors", p.serverActors);
        p.port = o.optInt("port", 7777); p.publicServer = o.optBoolean("publicServer", false);
        p.webAdmin = o.optBoolean("webAdmin", false); p.webAdminPort = o.optInt("webAdminPort", 5080);
        p.maxClientRate = o.optInt("maxClientRate", p.maxClientRate); p.tickRate = o.optInt("tickRate", p.tickRate);
        p.urlOptions = o.optString("urlOptions", ""); p.extraIni = list(o, "extraIni", p.extraIni);
        return p;
    }

    // ---- the engine side ----
    /** Map names as the URL and the map list want them: no folder, no ".unr". */
    static String mapName(String m) { m = m.trim(); int s = Math.max(m.lastIndexOf('/'), m.lastIndexOf('\\')); if (s >= 0) m = m.substring(s + 1); return m.toLowerCase().endsWith(".unr") ? m.substring(0, m.length() - 4) : m; }

    /** The server's start URL. */
    String url() {
        StringBuilder u = new StringBuilder(maps.isEmpty() ? "DR01" : mapName(maps.get(0)));
        u.append("?game=").append(gameType.trim());
        if (!mutators.isEmpty()) u.append("?mutator=").append(String.join(",", mutators));
        String extra = urlOptions.trim(); if (extra.startsWith("?")) extra = extra.substring(1);
        if (!extra.isEmpty()) u.append('?').append(extra);
        return u.toString();
    }

    /** Writes the profile into the server's ini (a fresh copy of 227's template). Returns notes for the log. */
    List<String> apply(IniFile ini) {
        List<String> notes = new ArrayList<>();
        String gri = "Engine.GameReplicationInfo", gi = "Engine.GameInfo", dm = "Klingons.DeathMatchGame", ml = "Klingons.KlingonMapListDM", ge = "Engine.GameEngine";
        ini.set(gri, "ServerName", serverName); ini.set(gri, "ShortName", shortName.isEmpty() ? serverName : shortName);
        ini.set(gri, "AdminName", adminName); ini.set(gri, "AdminEmail", adminEmail);
        ini.set(gri, "ShowMOTD", (motd1 + motd2 + motd3 + motd4).trim().isEmpty() ? "False" : "True");
        ini.set(gri, "MOTDLine1", motd1); ini.set(gri, "MOTDLine2", motd2); ini.set(gri, "MOTDLine3", motd3); ini.set(gri, "MOTDLine4", motd4);
        ini.set(gi, "AdminPassword", adminPassword); ini.set(gi, "GamePassword", gamePassword);
        ini.set(gi, "MaxPlayers", String.valueOf(maxPlayers)); ini.set(gi, "MaxSpectators", String.valueOf(maxSpectators));
        ini.set(dm, "FragLimit", String.valueOf(fragLimit)); ini.set(dm, "TimeLimit", String.valueOf(timeLimit));
        ini.set(dm, "InitialBots", String.valueOf(initialBots)); ini.set(dm, "bMultiPlayerBots", multiplayerBots ? "True" : "False");
        ini.set(dm, "bChangeLevels", changeLevels ? "True" : "False");
        List<String> ma = new ArrayList<>(); for (String m : maps) ma.add(mapName(m) + ".unr");
        // KHG's map list (Unreal 219): a fixed array, Maps[0] ... Maps[31]
        for (int i = 0; i < 32; i++) ini.set(ml, "Maps[" + i + "]", i < ma.size() ? ma.get(i) : "");
        List<String> actors = new ArrayList<>();
        for (String a : ini.getAll(ge, "ServerActors")) if (publicServer || !a.startsWith("UBrowser.UBrowserUplink")) actors.add(a);
        for (String a : serverActors) if (!actors.contains(a)) actors.add(a);
        ini.setList(ge, "ServerActors", actors);
        List<String> pk = ini.getAll(ge, "ServerPackages"); for (String p : serverPackages) if (!pk.contains(p)) pk.add(p);
        ini.setList(ge, "ServerPackages", pk);
        ini.set("UWebAdmin.WebAdminManager", "bEnabled", webAdmin ? "True" : "False"); ini.set("UWebAdmin.WebServer", "ListenPort", String.valueOf(webAdminPort));
        ini.set("IpDrv.TcpNetDriver", "MaxClientRate", String.valueOf(maxClientRate)); ini.set("IpDrv.TcpNetDriver", "NetServerMaxTickRate", String.valueOf(tickRate));
        ini.set("URL", "Port", String.valueOf(port));
        // extra lines: "[Section] Key=Value"; a key given more than once becomes a list
        java.util.LinkedHashMap<String, List<String>> extra = new java.util.LinkedHashMap<>();
        for (String l : extraIni) {
            l = l.trim(); if (l.isEmpty() || l.startsWith(";")) continue;
            int rb = l.indexOf(']'), eq = l.indexOf('=', rb + 1);
            if (!l.startsWith("[") || rb < 0 || eq < 0) { notes.add("extra ini line ignored (not \"[Section] Key=Value\"): " + l); continue; }
            String key = l.substring(1, rb).trim() + "\u0000" + l.substring(rb + 1, eq).trim();
            extra.computeIfAbsent(key, k -> new ArrayList<>()).add(l.substring(eq + 1).trim());
        }
        for (java.util.Map.Entry<String, List<String>> e : extra.entrySet()) {
            String[] sk = e.getKey().split("\u0000", 2);
            if (e.getValue().size() == 1) ini.set(sk[0], sk[1], e.getValue().get(0)); else ini.setList(sk[0], sk[1], e.getValue());
        }
        notes.add("profile \"" + name + "\": " + maps.size() + " maps, " + mutators.size() + " mutators, " + serverPackages.size() + " extra packages, "
            + serverActors.size() + " extra server actors" + (publicServer ? ", listed on the Internet master servers" : ", not listed (LAN / direct address)")
            + (webAdmin ? ", web admin on port " + webAdminPort : ""));
        return notes;
    }
}
