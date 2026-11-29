import java.io.File;
import java.io.ByteArrayOutputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.Enumeration;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import java.util.zip.ZipOutputStream;

import org.objectweb.asm.ClassReader;
import org.objectweb.asm.ClassVisitor;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.TypePath;

/**
 * Remove LocalVariableTable / LocalVariableTypeTable from every class in a jar.
 *
 * RoboVM's Soot based reader aborts with
 *   "Found LocalVariables do not refer to a variable with the same name"
 * when the rewritten bytecode (JvmDowngrader output) keeps a local variable
 * table whose slots no longer match the variable names. The table is debug
 * only, so dropping it is lossless for execution and keeps line numbers.
 */
public final class StripDebug {

    private StripDebug() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 2) {
            System.err.println("usage: StripDebug <in.jar> <out.jar>");
            System.exit(2);
        }
        int classes = 0;
        int stripped = 0;
        try (ZipFile zin = new ZipFile(new File(args[0]));
             ZipOutputStream zout = new ZipOutputStream(new FileOutputStream(args[1]))) {
            Enumeration<? extends ZipEntry> en = zin.entries();
            while (en.hasMoreElements()) {
                ZipEntry e = en.nextElement();
                byte[] in = readAll(zin.getInputStream(e));
                zout.putNextEntry(new ZipEntry(e.getName()));
                if (!e.getName().endsWith(".class")) {
                    zout.write(in);
                    zout.closeEntry();
                    continue;
                }
                classes++;
                ClassReader cr = new ClassReader(in);
                ClassWriter cw = new ClassWriter(0);
                ClassVisitor cv = new ClassVisitor(Opcodes.ASM9, cw) {
                    @Override
                    public MethodVisitor visitMethod(int access, String name, String desc,
                                                     String sig, String[] exceptions) {
                        MethodVisitor mv = super.visitMethod(access, name, desc, sig, exceptions);
                        return new MethodVisitor(Opcodes.ASM9, mv) {
                            @Override
                            public void visitLocalVariable(String vName, String vDesc, String vSig,
                                                           Label start, Label end, int index) {
                                // dropped on purpose
                            }

                            @Override
                            public org.objectweb.asm.AnnotationVisitor visitLocalVariableAnnotation(
                                    int typeRef, TypePath typePath, Label[] start, Label[] end,
                                    int[] index, String desc, boolean visible) {
                                return null; // dropped on purpose
                            }
                        };
                    }
                };
                cr.accept(cv, 0);
                zout.write(cw.toByteArray());
                stripped++;
                zout.closeEntry();
            }
        }
        System.out.println("StripDebug " + new File(args[0]).getName()
                + ": classes=" + classes + " stripped=" + stripped);
    }

    private static byte[] readAll(InputStream in) throws IOException {
        try (InputStream s = in) {
            byte[] buf = new byte[8192];
            java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
            int n;
            while ((n = s.read(buf)) > 0) {
                out.write(buf, 0, n);
            }
            return out.toByteArray();
        }
    }
}
