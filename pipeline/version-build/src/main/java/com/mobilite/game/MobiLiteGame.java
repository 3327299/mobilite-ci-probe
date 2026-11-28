package com.mobilite.game;

import org.robovm.apple.foundation.NSNumber;
import org.robovm.apple.foundation.NSObject;
import org.robovm.objc.annotation.CustomClass;
import org.robovm.objc.annotation.Method;

/**
 * 版本二进制的入口。Swift 壳通过 ObjC runtime 找这个类：
 *
 *   NSClassFromString("MobiLiteGame") -> +startWithConfig:(NSString*) -> NSNumber
 *
 * 必须用 @CustomClass 把 Java 类导出成 ObjC 类。@NativeClass 语义相反
 * （表示这个 Java 类包着一个已存在的原生 ObjC 类），用它导出的类不会注册到
 * ObjC runtime，NSClassFromString 永远拿不到。
 *
 * framework 的 module initializer（librobovm-frameworksupport）会在 dlopen 时
 * 自己起 JVM 并预加载所有 @CustomClass 类，所以壳只需要 dlopen + 发消息。
 */
@CustomClass("MobiLiteGame")
public class MobiLiteGame extends NSObject {

    @Method(selector = "startWithConfig:")
    public static NSNumber startWithConfig(String json) {
        int rc = 1;
        LaunchConfig cfg;
        try {
            cfg = LaunchConfig.parse(json);
            GameLog.open(cfg.logsDir, cfg.versionID);
            GameLog.write("entry: json received, length=" + (json == null ? 0 : json.length()));
            GameLog.write("version=" + cfg.versionID + " javaMajor=" + cfg.javaMajor
                    + " memory=" + cfg.memoryMB + "MB " + cfg.renderWidth + "x" + cfg.renderHeight
                    + " fps=" + (cfg.maxFps >= 260 ? "unlimited" : String.valueOf(cfg.maxFps))
                    + " rd=" + cfg.renderDistance + " vsync=" + cfg.vsync);
            GameLog.write("gameDir=" + cfg.gameDir);
            GameLog.write("user=" + cfg.username + " uuid=" + cfg.uuid);

            rc = GameBootstrap.run(cfg);
        } catch (Throwable t) {
            rc = 2;
            System.out.println("[MobiLite] FATAL: " + t);
            t.printStackTrace();
            try {
                GameLog.write("FATAL: " + t);
                GameLog.write(stack(t));
            } catch (Throwable ignored) {
                // 日志都开不出来时只能靠 stdout（Console.app 能看到）
            }
        } finally {
            try {
                GameLog.close();
            } catch (Throwable ignored) {
            }
        }
        return NSNumber.valueOf(rc);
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
}
