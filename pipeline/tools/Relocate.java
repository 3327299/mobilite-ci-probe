import org.objectweb.asm.ClassReader;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.commons.ClassRemapper;
import org.objectweb.asm.commons.Remapper;

import java.io.File;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Enumeration;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;
import java.util.jar.JarEntry;
import java.util.jar.JarFile;
import java.util.jar.JarOutputStream;

/**
 * 把一个 jar 里所有「常量池引用」按映射表重写；可选地把 class 自身的名字（entry 名）也搬走。
 *
 * 为什么需要：MobiVM 3.0.1 的 Java9RuntimePath 把 jrt:/modules 下**所有模块**都塞进 Soot 的
 * bootclasspath，于是 java.awt / jdk.jfr / javax.sound 这些 JDK 自带类在 Soot 眼里永远
 * "先存在"，我们造的桩（classpath 在 bootclasspath 之后）根本抢不过它，反而撞
 *   Attempting to add method void <init>() to class jdk.jfr.Event,
 *   but the class already has a method with that signature.
 *
 * 解法：桩不要叫 java/awt/Color，改叫 com/mobilite/shim/java/awt/Color，同时把 aot-input 里
 * 所有对 java/awt/Color 的引用重映射过去。名字不冲突 → Soot 只看到我们的桩 →
 * 桌面 JDK 的实现（以及它那一堆 native）永远不会被链进 iOS 二进制。
 *
 * 用法：
 *   Relocate <in.jar> <out.jar|-> <map.txt> [--rename-entries]
 * map.txt 每行：旧内部名 新内部名（如 java/awt/Color com/mobilite/shim/java/awt/Color），# 开头为注释。
 */
public class Relocate {

  public static void main(String[] args) throws Exception {
    if (args.length < 3) {
      System.err.println("用法: Relocate <in.jar> <out.jar|-> <map.txt> [--rename-entries]");
      System.exit(2);
    }
    File in = new File(args[0]);
    String outPath = args[1];
    boolean renameEntries = args.length > 3 && "--rename-entries".equals(args[3]);

    Map<String, String> map = new LinkedHashMap<>();
    for (String raw : Files.readAllLines(new File(args[2]).toPath(), StandardCharsets.UTF_8)) {
      String line = raw.trim();
      if (line.isEmpty() || line.startsWith("#")) continue;
      String[] p = line.split("\\s+");
      if (p.length < 2) continue;
      map.put(p[0], p[1]);
    }
    if (map.isEmpty()) {
      System.err.println("[relocate] 映射表是空的，直接拷贝");
      Files.copy(in.toPath(), new File(outPath).toPath(),
          java.nio.file.StandardCopyOption.REPLACE_EXISTING);
      return;
    }

    final Remapper remapper = new Remapper() {
      @Override
      public String map(String internalName) {
        String hit = map.get(internalName);
        return hit != null ? hit : internalName;
      }
    };

    Set<String> mapped = new LinkedHashSet<>();
    int classes = 0, renamed = 0;

    File tmp = new File(outPath + ".tmp");
    try (JarFile jf = new JarFile(in);
         JarOutputStream jos = new JarOutputStream(new java.io.BufferedOutputStream(
             Files.newOutputStream(tmp.toPath())))) {
      jos.setComment(jf.getComment());
      Enumeration<JarEntry> en = jf.entries();
      while (en.hasMoreElements()) {
        JarEntry e = en.nextElement();
        String name = e.getName();
        if (e.isDirectory()) {
          jos.putNextEntry(new JarEntry(name));
          jos.closeEntry();
          continue;
        }
        String newName = name;
        if (name.endsWith(".class")) {
          String base = name.substring(0, name.length() - 6);
          if (renameEntries && map.containsKey(base)) {
            newName = map.get(base) + ".class";
            renamed++;
          }
          try (InputStream is = jf.getInputStream(e)) {
            ClassReader cr = new ClassReader(is);
            ClassWriter cw = new ClassWriter(0);
            ClassVisitorBridge cv = new ClassVisitorBridge(cw, remapper, map, mapped);
            cr.accept(cv, 0);
            JarEntry ne = new JarEntry(newName);
            ne.setTime(e.getTime());
            jos.putNextEntry(ne);
            jos.write(cw.toByteArray());
            jos.closeEntry();
          }
          classes++;
        } else {
          JarEntry ne = new JarEntry(newName);
          ne.setTime(e.getTime());
          jos.putNextEntry(ne);
          try (InputStream is = jf.getInputStream(e)) {
            is.transferTo(jos);
          }
          jos.closeEntry();
        }
      }
    }

    if ("-".equals(outPath)) {
      tmp.delete();
    } else {
      Files.move(tmp.toPath(), new File(outPath).toPath(),
          java.nio.file.StandardCopyOption.REPLACE_EXISTING);
    }
    System.out.println("[relocate] " + in.getName() + " classes=" + classes
        + " renamed=" + renamed + " hits=" + mapped.size()
        + (outPath.equals("-") ? " (dry-run)" : " -> " + outPath));
    if (!mapped.isEmpty()) {
      int shown = 0;
      for (String m : mapped) {
        if (shown++ >= 12) { System.out.println("[relocate]   ...共 " + mapped.size() + " 个名字被改到"); break; }
        System.out.println("[relocate]   * " + m);
      }
    }
  }

  /** ClassRemapper 之外再记一笔：真正出现了哪些被映射的名字，方便证据核对。 */
  static class ClassVisitorBridge extends ClassRemapper {
    private final Map<String, String> map;
    private final Set<String> seen;

    ClassVisitorBridge(ClassWriter cw, Remapper r, Map<String, String> map, Set<String> seen) {
      super(cw, r);
      this.map = map;
      this.seen = seen;
    }

    @Override
    public void visit(int version, int access, String name, String sig, String superName,
                      String[] interfaces) {
      note(name); note(superName);
      if (interfaces != null) for (String i : interfaces) note(i);
      super.visit(version, access, name, sig, superName, interfaces);
    }

    @Override
    public org.objectweb.asm.MethodVisitor visitMethod(int access, String name, String desc,
                                                       String sig, String[] ex) {
      noteDesc(desc);
      if (ex != null) for (String x : ex) note(x);
      return super.visitMethod(access, name, desc, sig, ex);
    }

    @Override
    public org.objectweb.asm.FieldVisitor visitField(int access, String name, String desc,
                                                     String sig, Object value) {
      noteDesc(desc);
      return super.visitField(access, name, desc, sig, value);
    }

    private void noteDesc(String desc) {
      if (desc == null) return;
      int i = 0;
      while (i < desc.length()) {
        if (desc.charAt(i) == 'L') {
          int j = desc.indexOf(';', i);
          if (j < 0) break;
          note(desc.substring(i + 1, j));
          i = j + 1;
        } else {
          i++;
        }
      }
    }

    private void note(String internalName) {
      if (internalName != null && map.containsKey(internalName)) seen.add(internalName);
    }
  }
}
