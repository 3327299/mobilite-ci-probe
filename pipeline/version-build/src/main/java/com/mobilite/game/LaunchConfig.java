package com.mobilite.game;

/**
 * 壳 → 游戏的启动参数。字段名必须和 Swift 侧 GameLaunchConfig 一致。
 */
public final class LaunchConfig {
    public String versionID = "";
    public int javaMajor = 21;
    public String gameDir = "";
    public String savesDir = "";
    public String assetsDir = "";
    public String nativesDir = "";
    public String logsDir = "";
    public String username = "";
    public String uuid = "";
    public String accessToken = "";
    public String skinVariant = "classic";
    public int memoryMB = 2048;
    public int renderWidth = 1920;
    public int renderHeight = 1080;
    public String locale = "zh_CN";
    public boolean fullscreen = true;
    public boolean offline = false;
    public int maxFps = 260;
    public int renderDistance = 4;
    public boolean vsync = false;

    /** 不引第三方 JSON 库：只抓本项目需要的字段，够用且没有依赖。 */
    public static LaunchConfig parse(String json) {
        LaunchConfig c = new LaunchConfig();
        if (json == null) return c;
        c.versionID = str(json, "versionID", c.versionID);
        c.javaMajor = (int) num(json, "javaMajor", c.javaMajor);
        c.gameDir = str(json, "gameDir", c.gameDir);
        c.savesDir = str(json, "savesDir", c.savesDir);
        c.assetsDir = str(json, "assetsDir", c.assetsDir);
        c.nativesDir = str(json, "nativesDir", c.nativesDir);
        c.logsDir = str(json, "logsDir", c.logsDir);
        c.username = str(json, "username", c.username);
        c.uuid = str(json, "uuid", c.uuid);
        c.accessToken = str(json, "accessToken", c.accessToken);
        c.skinVariant = str(json, "skinVariant", c.skinVariant);
        c.memoryMB = (int) num(json, "memoryMB", c.memoryMB);
        c.renderWidth = (int) num(json, "renderWidth", c.renderWidth);
        c.renderHeight = (int) num(json, "renderHeight", c.renderHeight);
        c.locale = str(json, "locale", c.locale);
        c.fullscreen = bool(json, "fullscreen", c.fullscreen);
        c.offline = bool(json, "offline", c.offline);
        c.maxFps = (int) num(json, "maxFps", c.maxFps);
        c.renderDistance = (int) num(json, "renderDistance", c.renderDistance);
        c.vsync = bool(json, "vsync", c.vsync);
        return c;
    }

    private static int idx(String json, String key) {
        return json.indexOf("\"" + key + "\"");
    }

    static String str(String json, String key, String fallback) {
        int i = idx(json, key);
        if (i < 0) return fallback;
        int colon = json.indexOf(':', i);
        int q1 = json.indexOf('"', colon + 1);
        if (colon < 0 || q1 < 0) return fallback;
        StringBuilder sb = new StringBuilder();
        for (int p = q1 + 1; p < json.length(); p++) {
            char ch = json.charAt(p);
            if (ch == '\\' && p + 1 < json.length()) { sb.append(json.charAt(++p)); continue; }
            if (ch == '"') break;
            sb.append(ch);
        }
        return sb.toString();
    }

    static double num(String json, String key, double fallback) {
        int i = idx(json, key);
        if (i < 0) return fallback;
        int colon = json.indexOf(':', i);
        if (colon < 0) return fallback;
        int p = colon + 1;
        while (p < json.length() && (json.charAt(p) == ' ' || json.charAt(p) == '\n')) p++;
        int start = p;
        while (p < json.length() && (Character.isDigit(json.charAt(p)) || json.charAt(p) == '-' || json.charAt(p) == '.')) p++;
        if (p == start) return fallback;
        try { return Double.parseDouble(json.substring(start, p)); } catch (NumberFormatException e) { return fallback; }
    }

    static boolean bool(String json, String key, boolean fallback) {
        int i = idx(json, key);
        if (i < 0) return fallback;
        int colon = json.indexOf(':', i);
        if (colon < 0) return fallback;
        return json.startsWith("true", colon + 1) || json.indexOf("true", colon) == colon + 1;
    }
}
