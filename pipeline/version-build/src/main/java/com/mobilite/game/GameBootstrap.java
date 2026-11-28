package com.mobilite.game;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.lang.reflect.Method;

/**
 * 真正的游戏引导位置。
 *
 * 现在的行为：
 *   1. 校验目录、把壳传来的参数打进日志（无论后面成不成，先留证据）
 *   2. 反射找 net.minecraft.client.main.Main
 *        - 找不到：说明这一版 AOT 是窄口径（只编了 com.mobilite.game.**），
 *          链路验证到此为止，返回 6 并写明原因（6 = 没有 MC 主类，不是"正常退出"）
 *        - 找到：用反射调用 Main.main，异常全部落日志后返回 4
 *
 * 为什么用反射而不是直接 net.minecraft.client.main.Main.main(...)：
 * 直接引用会让编译器在 AOT 阶段强制解析 MC 的整条类链（包括 java.awt），
 * 窄口径构建会因此整个失败；反射只在运行期按名字找，找不到就是可控的
 * NoClassDefFoundError，能老实报出来。
 */
public final class GameBootstrap {

    private static final String MC_MAIN = "net.minecraft.client.main.Main";

    public static int run(LaunchConfig cfg) {
        GameLog.write("bootstrap: 校验目录");
        if (cfg.gameDir == null || cfg.gameDir.isEmpty()) {
            GameLog.write("error: gameDir 为空，壳传参不对");
            return 3;
        }
        File gameDir = new File(cfg.gameDir);
        if (!gameDir.isDirectory()) {
            GameLog.write("error: gameDir 不存在: " + cfg.gameDir);
            return 3;
        }

        GameLog.write("bootstrap: 堆上限 " + cfg.memoryMB + "MB · 视口 "
                + cfg.renderWidth + "x" + cfg.renderHeight);
        GameLog.write("bootstrap: 语言 " + cfg.locale + " · 皮肤 " + cfg.skinVariant);
        GameLog.write("bootstrap: " + (cfg.offline ? "离线模式（userType=legacy，不做会话校验）"
                                                 : "正版模式（token 长度 " + (cfg.accessToken == null ? 0 : cfg.accessToken.length()) + "）"));

        Class<?> main;
        try {
            main = Class.forName(MC_MAIN);
        } catch (Throwable t) {
            GameLog.write("bootstrap: 本版二进制里没有 " + MC_MAIN + "（窄口径构建，只验证链路）");
            GameLog.write("bootstrap: 链路通，但进不了游戏；要真的启动必须用 scope=full 重编");
            GameLog.write("bootstrap: Class.forName 抛的是 " + t);
            // 不能返回 0：0 的语义是"游戏正常退出"，会把窄口径冒充成成功。
            return 6;
        }

        String[] args = buildArgs(cfg, gameDir);
        GameLog.write("bootstrap: 找到 " + MC_MAIN + "，参数 " + args.length + " 项");
        for (int i = 0; i < args.length; i += 2) {
            if (i + 1 < args.length) {
                GameLog.write("bootstrap:   " + args[i] + "=" + args[i + 1]);
            }
        }

        try {
            Method m = main.getMethod("main", String[].class);
            GameLog.write("bootstrap: 调用 Main.main");
            m.invoke(null, (Object) args);
            GameLog.write("bootstrap: Main.main 正常返回（游戏已退出）");
            return 0;
        } catch (Throwable t) {
            Throwable cause = t.getCause() != null ? t.getCause() : t;
            GameLog.write("bootstrap: Main.main 抛出 " + cause);
            GameLog.write(stack(cause));
            System.out.println("[MobiLite] bootstrap failed: " + cause);
            cause.printStackTrace();
            return 4;
        }
    }

    private static String[] buildArgs(LaunchConfig cfg, File gameDir) {
        String assetIndex = readAssetIndex(new File(gameDir, "version.json"));
        String userType = cfg.offline ? "legacy" : "msa";
        String assets = cfg.assetsDir == null || cfg.assetsDir.isEmpty()
                ? new File(gameDir, "assets").getAbsolutePath()
                : cfg.assetsDir;
        return new String[] {
                "--username", cfg.username,
                "--version", cfg.versionID,
                "--gameDir", cfg.gameDir,
                "--assetsDir", assets,
                "--assetIndex", assetIndex,
                "--uuid", cfg.uuid,
                "--accessToken", cfg.accessToken == null ? "" : cfg.accessToken,
                "--userType", userType,
                "--versionType", "release",
                "--width", String.valueOf(cfg.renderWidth),
                "--height", String.valueOf(cfg.renderHeight),
                "--fullscreenWidth", String.valueOf(cfg.renderWidth),
                "--fullscreenHeight", String.valueOf(cfg.renderHeight),
                "--fullscreen", cfg.fullscreen ? "true" : "false",
                "--clientId", "",
                "--xuid", "",
        };
    }

    /** 从游戏目录里的 version.json 抠 assetIndex.id；抠不到就给 1.21.4 的已知值。 */
    private static String readAssetIndex(File versionJSON) {
        String fallback = "19";
        try {
            String text = new String(readAll(versionJSON), "UTF-8");
            int at = text.indexOf("\"assetIndex\"");
            if (at < 0) return fallback;
            int id = text.indexOf("\"id\"", at);
            if (id < 0) return fallback;
            int q1 = text.indexOf('"', id + 4);
            if (q1 < 0) return fallback;
            int q2 = text.indexOf('"', q1 + 1);
            if (q2 < 0) return fallback;
            return text.substring(q1 + 1, q2);
        } catch (Throwable t) {
            return fallback;
        }
    }

    private static byte[] readAll(File f) throws IOException {
        InputStream in = new FileInputStream(f);
        try {
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) {
                bos.write(buf, 0, n);
            }
            return bos.toByteArray();
        } finally {
            in.close();
        }
    }

    private static String stack(Throwable t) {
        StringBuilder sb = new StringBuilder();
        StackTraceElement[] els = t.getStackTrace();
        for (int i = 0; i < els.length && i < 40; i++) {
            sb.append("  at ").append(els[i]).append('\n');
        }
        Throwable cause = t.getCause();
        if (cause != null) {
            sb.append("caused by: ").append(cause).append('\n');
        }
        return sb.toString();
    }

    private GameBootstrap() {}
}
