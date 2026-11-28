package com.mobilite.game;

import java.io.File;
import java.io.FileWriter;
import java.io.IOException;
import java.io.PrintWriter;

/** 游戏侧日志：写到隔离目录的 logs/ 下，壳那边也能读到（Documents 可见） */
public final class GameLog {
    private static PrintWriter out;

    public static void open(String logsDir, String versionID) {
        try {
            File dir = new File(logsDir);
            dir.mkdirs();
            out = new PrintWriter(new FileWriter(new File(dir, "game-" + versionID + ".log"), true), true);
        } catch (IOException e) {
            out = new PrintWriter(System.out, true);
        }
    }

    public static void write(String s) {
        if (out != null) {
            out.println("[MobiLite] " + s);
            out.flush();
        }
        System.out.println("[MobiLite] " + s);
    }

    public static void close() {
        if (out != null) { out.flush(); out.close(); out = null; }
    }
}
