import java.util.*;
import java.util.zip.*;
import java.io.*;

/** 用 Java 8 的真校验器逐个加载类：加载 + 反射取成员 → 触发链接与字节码校验。 */
public class V {
    public static void main(String[] a) throws Exception {
        ZipFile z = new ZipFile(a[0]);
        ClassLoader cl = ClassLoader.getSystemClassLoader();
        int ok = 0, fail = 0;
        Enumeration<? extends ZipEntry> e = z.entries();
        while (e.hasMoreElements()) {
            ZipEntry en = e.nextElement();
            String n = en.getName();
            if (!n.endsWith(".class") || n.startsWith("META-INF")) continue;
            String cn = n.substring(0, n.length() - 6).replace('/', '.');
            try {
                Class<?> c = Class.forName(cn, false, cl);
                c.getDeclaredMethods();
                c.getDeclaredFields();
                ok++;
            } catch (Throwable t) {
                fail++;
                if (fail <= 15) System.out.println("FAIL " + cn + " : " + t);
            }
        }
        System.out.println("verify ok=" + ok + " fail=" + fail);
        if (fail > 0) System.exit(1);
    }
}
