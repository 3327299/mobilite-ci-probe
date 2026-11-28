package com.mobilite.probe;

import java.io.File;
import java.io.FileWriter;
import java.io.IOException;

import org.robovm.apple.foundation.NSNumber;
import org.robovm.apple.foundation.NSObject;
import org.robovm.objc.annotation.Method;
import org.robovm.objc.annotation.ObjCClass;

/**
 * 探针 A 的唯一任务：证明「MobiVM 编出来的东西能在真机上被 dlopen、能执行 Java 代码、
 * 能写文件、能返回值」。
 *
 * 它刻意什么都不做 —— 不碰 GL、不碰 MC。这样失败时只可能是 AOT/加载本身的问题。
 */
@ObjCClass("ProbeMain")
public class ProbeMain extends NSObject {

    @Method(selector = "startWithConfig:")
    public static NSNumber startWithConfig(String json) {
        StringBuilder sb = new StringBuilder();
        sb.append("ProbeMain 执行了\n");
        sb.append("json=").append(json).append('\n');
        sb.append("java.version=").append(System.getProperty("java.version")).append('\n');
        sb.append("java.vm.name=").append(System.getProperty("java.vm.name")).append('\n');
        sb.append("freeMemory=").append(Runtime.getRuntime().freeMemory() / 1024 / 1024).append("MB\n");

        try {
            File dir = new File(System.getenv("HOME") == null ? "." : System.getenv("HOME"));
            File out = new File(dir, "Documents/ProbeA.log");
            out.getParentFile().mkdirs();
            FileWriter w = new FileWriter(out, true);
            w.write(sb.toString());
            w.close();
        } catch (IOException e) {
            sb.append("写文件失败: ").append(e.getMessage());
        }
        System.out.println("[ProbeA] " + sb.toString().replace("\n", " | "));
        return NSNumber.valueOf(0);
    }
}
