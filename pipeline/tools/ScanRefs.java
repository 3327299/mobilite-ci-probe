import org.objectweb.asm.*;
import java.io.*;
import java.util.*;
import java.util.zip.*;

/**
 * 扫一个 jar（或多个 jar）里所有常量池级别的类/成员引用，
 * 和一份"已有类"清单对比，输出缺失的 owner → 成员签名。
 *
 * 用法：
 *   java -cp asm.jar ScanRefs.java <target.jar> <have.jars分隔:> <out.txt>
 *
 * out.txt 每行：
 *   C <owner>                     类被引用（checkcast/new/字段描述符等）
 *   I <owner>                     被 invokeinterface 引用 → 必须是 interface
 *   M <owner> <name> <desc> <1静态|0实例>
 *   F <owner> <name> <desc> <1静态|0实例>
 */
public class ScanRefs {

    static final Set<String> have = new HashSet<>();
    static final Set<String> missingClasses = new TreeSet<>();
    static final Set<String> interfaces = new TreeSet<>();
    static final Set<String> methods = new TreeSet<>();
    static final Set<String> fields = new TreeSet<>();

    public static void main(String[] args) throws Exception {
        String target = args[0];
        String haveJars = args[1];
        String out = args[2];

        for (String j : haveJars.split(":")) {
            if (j.isEmpty()) continue;
            try (ZipFile z = new ZipFile(j)) {
                Enumeration<? extends ZipEntry> e = z.entries();
                while (e.hasMoreElements()) {
                    String n = e.nextElement().getName();
                    if (n.endsWith(".class")) have.add(n.substring(0, n.length() - 6));
                }
            }
        }

        // 目标 jar 自己的类也算"有"
        Set<String> targetClasses = new HashSet<>();
        try (ZipFile z = new ZipFile(target)) {
            Enumeration<? extends ZipEntry> e = z.entries();
            while (e.hasMoreElements()) {
                String n = e.nextElement().getName();
                if (n.endsWith(".class")) targetClasses.add(n.substring(0, n.length() - 6));
            }
            have.addAll(targetClasses);
            e = z.entries();
            while (e.hasMoreElements()) {
                ZipEntry en = e.nextElement();
                if (!en.getName().endsWith(".class")) continue;
                ClassReader cr = new ClassReader(z.getInputStream(en));
                cr.accept(new Collector(), ClassReader.SKIP_DEBUG | ClassReader.SKIP_FRAMES);
            }
        }

        PrintWriter pw = new PrintWriter(new OutputStreamWriter(new FileOutputStream(out), "UTF-8"));
        for (String c : missingClasses) pw.println("C " + c);
        for (String c : interfaces) pw.println("I " + c);
        for (String m : methods) pw.println(m);
        for (String f : fields) pw.println(f);
        pw.close();
        System.out.println("missing candidates: " + missingClasses.size()
                + " classes, " + methods.size() + " methods, " + fields.size() + " fields -> " + out);
    }

    static boolean known(String owner) {
        return have.contains(owner) || !missingClasses.contains(owner) && false;
    }

    static void noteClass(String owner) {
        if (owner == null || owner.startsWith("[")) return;
        if (have.contains(owner)) return;
        missingClasses.add(owner);
    }

    static class Collector extends ClassVisitor {
        Collector() { super(Opcodes.ASM9); }

        @Override public void visit(int v, int acc, String name, String sig, String sup, String[] itf) {
            // 目标 jar 内的类不在缺失集合里
        }

        @Override public FieldVisitor visitField(int acc, String name, String desc, String sig, Object val) {
            typeOf(desc);
            return null;
        }

        @Override public MethodVisitor visitMethod(int acc, String name, String desc, String sig, String[] ex) {
            Type mt = Type.getMethodType(desc);
            for (Type t : mt.getArgumentTypes()) typeOf(t.getDescriptor());
            typeOf(mt.getReturnType().getDescriptor());
            return new MethodVisitor(Opcodes.ASM9) {
                @Override public void visitTypeInsn(int op, String type) { noteClass(type); }
                @Override public void visitFieldInsn(int op, String owner, String name, String desc) {
                    typeOf(desc);
                    noteClass(owner);
                    if (have.contains(owner)) return;
                    boolean stat = op == Opcodes.GETSTATIC || op == Opcodes.PUTSTATIC;
                    fields.add("F " + owner + " " + name + " " + desc + " " + (stat ? "1" : "0"));
                }
                @Override public void visitMethodInsn(int op, String owner, String name, String desc, boolean itf) {
                    Type mt = Type.getMethodType(desc);
                    for (Type t : mt.getArgumentTypes()) typeOf(t.getDescriptor());
                    typeOf(mt.getReturnType().getDescriptor());
                    noteClass(owner);
                    if (op == Opcodes.INVOKEINTERFACE) interfaces.add(owner);
                    if (have.contains(owner)) return;
                    boolean stat = op == Opcodes.INVOKESTATIC;
                    methods.add("M " + owner + " " + name + " " + desc + " " + (stat ? "1" : "0"));
                }
                @Override public void visitTryCatchBlock(Label s, Label e, Label h, String type) { noteClass(type); }
                @Override public void visitLdcInsn(Object v) {
                    if (v instanceof Type) typeOf(((Type) v).getDescriptor());
                }
            };
        }

        @Override public void visitInnerClass(String name, String outer, String inner, int acc) { noteClass(outer); }
    }

    static void typeOf(String desc) {
        if (desc == null) return;
        if (desc.startsWith("L")) {
            noteClass(desc.substring(1, desc.length() - 1));
        } else if (desc.startsWith("[")) {
            Type t = Type.getType(desc);
            while (t.getSort() == Type.ARRAY) t = t.getElementType();
            if (t.getSort() == Type.OBJECT) noteClass(t.getInternalName());
        }
    }
}
