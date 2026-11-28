import org.objectweb.asm.*;
import java.io.*;
import java.util.*;
import java.util.zip.*;

/**
 * 按 ScanRefs 输出的引用清单生成"编译期桩"。
 *
 * 只解决一件事：让 MobiVM 的 AOT 链接器能找到类和方法，不再因为
 * 「java/awt/xxx not found」直接终止编译。**运行时语义一律是空壳**
 * （返回 0 / null / false），所以只适合放在不进热路径的包上
 * （AWT / Swing / ImageIO / JFR / JMX / Sound）。
 *
 * 用法：java -cp asm.jar GenStubs <refs.txt> <out.jar> [skip.txt]
 *   refs.txt：ScanRefs 的 C/I/M/F 行
 *   skip.txt：每行一个 owner，命中则跳过（例如 desugar 已经提供的类）
 */
public class GenStubs {

    static class Cls {
        boolean isInterface = false;
        int refCount = 0;
        final Map<String, boolean[]> methods = new TreeMap<>(); // desc+name -> [static]
        final Map<String, String> methodDesc = new HashMap<>();
        final Map<String, Boolean> methodStatic = new HashMap<>();
        final Map<String, String> fields = new TreeMap<>();     // name+desc
        final Map<String, Boolean> fieldStatic = new HashMap<>();
    }

    public static void main(String[] args) throws Exception {
        String refs = args[0];
        String out = args[1];
        Set<String> skip = new HashSet<>();
        if (args.length > 2) {
            try (BufferedReader r = new BufferedReader(new InputStreamReader(new FileInputStream(args[2]), "UTF-8"))) {
                String l;
                while ((l = r.readLine()) != null) if (!l.trim().isEmpty()) skip.add(l.trim());
            } catch (IOException ignore) { }
        }

        Map<String, Cls> classes = new TreeMap<>();
        try (BufferedReader r = new BufferedReader(new InputStreamReader(new FileInputStream(refs), "UTF-8"))) {
            String line;
            while ((line = r.readLine()) != null) {
                String[] p = line.split(" ");
                if (p.length < 2) continue;
                String kind = p[0];
                String owner = p[1];
                if (skip.contains(owner)) continue;
                Cls c = classes.computeIfAbsent(owner, k -> new Cls());
                c.refCount++;
                if (kind.equals("I")) c.isInterface = true;
                if (kind.equals("M") && p.length == 5) {
                    String key = p[2] + p[3];
                    c.methodDesc.put(key, p[3]);
                    c.methodStatic.put(key, p[4].equals("1"));
                }
                if (kind.equals("F") && p.length == 5) {
                    String key = p[2] + "\u0000" + p[3];
                    c.fields.put(key, p[3]);
                    c.fieldStatic.put(key, p[4].equals("1"));
                }
            }
        }

        int made = 0;
        try (ZipOutputStream zos = new ZipOutputStream(new FileOutputStream(out))) {
            for (Map.Entry<String, Cls> e : classes.entrySet()) {
                String name = e.getKey();
                if (name.startsWith("[")) continue;
                if (name.equals("java/lang/Object") || name.startsWith("java/lang/Object$")) continue;
                byte[] bytes = build(name, e.getValue());
                zos.putNextEntry(new ZipEntry(name + ".class"));
                zos.write(bytes);
                zos.closeEntry();
                made++;
            }
        }
        System.out.println("stub classes generated: " + made + " -> " + out);
    }

    static String superOf(String name) {
        String simple = name.substring(name.lastIndexOf('/') + 1);
        if (simple.contains("Exception")) return "java/lang/RuntimeException";
        if (simple.endsWith("Error")) return "java/lang/Error";
        return "java/lang/Object";
    }

    static byte[] build(String name, Cls c) {
        ClassWriter cw = new ClassWriter(ClassWriter.COMPUTE_MAXS);
        String sup = c.isInterface ? "java/lang/Object" : superOf(name);
        int acc = Opcodes.ACC_PUBLIC | Opcodes.ACC_SUPER;
        if (c.isInterface) acc = Opcodes.ACC_PUBLIC | Opcodes.ACC_INTERFACE | Opcodes.ACC_ABSTRACT;
        cw.visit(Opcodes.V1_8, acc, name, null, sup, null);

        // 错误/异常类的无参构造，方便被 throw / 被 new
        if (!c.isInterface) {
            MethodVisitor mv = cw.visitMethod(Opcodes.ACC_PUBLIC, "<init>", "()V", null, null);
            mv.visitCode();
            mv.visitVarInsn(Opcodes.ALOAD, 0);
            mv.visitMethodInsn(Opcodes.INVOKESPECIAL, sup, "<init>", "()V", false);
            mv.visitInsn(Opcodes.RETURN);
            mv.visitMaxs(0, 0);
            mv.visitEnd();
        }

        for (Map.Entry<String, String> f : c.fields.entrySet()) {
            String nm = f.getKey().split("\u0000")[0];
            int fs = Opcodes.ACC_PUBLIC;
            if (Boolean.TRUE.equals(c.fieldStatic.get(f.getKey()))) fs |= Opcodes.ACC_STATIC;
            cw.visitField(fs, nm, f.getValue(), null, null).visitEnd();
        }

        for (Map.Entry<String, String> m : c.methodDesc.entrySet()) {
            String key = m.getKey();
            String desc = m.getValue();
            String mname = key.substring(0, key.length() - desc.length());
            boolean stat = Boolean.TRUE.equals(c.methodStatic.get(key));
            int ms = Opcodes.ACC_PUBLIC;
            if (stat) ms |= Opcodes.ACC_STATIC;
            if (c.isInterface) {
                ms |= Opcodes.ACC_ABSTRACT;
                cw.visitMethod(ms, mname, desc, null, null).visitEnd();
                continue;
            }
            if (mname.equals("<init>") || mname.equals("<clinit>")) {
                if (mname.equals("<clinit>")) continue;
                MethodVisitor mv = cw.visitMethod(ms, "<init>", desc, null, null);
                mv.visitCode();
                mv.visitVarInsn(Opcodes.ALOAD, 0);
                mv.visitMethodInsn(Opcodes.INVOKESPECIAL, superOf(name), "<init>", "()V", false);
                mv.visitInsn(Opcodes.RETURN);
                mv.visitMaxs(0, 0);
                mv.visitEnd();
                continue;
            }
            MethodVisitor mv = cw.visitMethod(ms, mname, desc, null, null);
            mv.visitCode();
            Type ret = Type.getReturnType(desc);
            switch (ret.getSort()) {
                case Type.VOID: mv.visitInsn(Opcodes.RETURN); break;
                case Type.BOOLEAN: case Type.BYTE: case Type.CHAR:
                case Type.SHORT: case Type.INT:
                    mv.visitInsn(Opcodes.ICONST_0); mv.visitInsn(Opcodes.IRETURN); break;
                case Type.LONG: mv.visitInsn(Opcodes.LCONST_0); mv.visitInsn(Opcodes.LRETURN); break;
                case Type.FLOAT: mv.visitInsn(Opcodes.FCONST_0); mv.visitInsn(Opcodes.FRETURN); break;
                case Type.DOUBLE: mv.visitInsn(Opcodes.DCONST_0); mv.visitInsn(Opcodes.DRETURN); break;
                default: mv.visitInsn(Opcodes.ACONST_NULL); mv.visitInsn(Opcodes.ARETURN); break;
            }
            mv.visitMaxs(0, 0);
            mv.visitEnd();
        }
        cw.visitEnd();
        return cw.toByteArray();
    }
}
