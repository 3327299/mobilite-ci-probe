/*
 * Cross-checks every org/lwjgl reference found in client.jar against the compiled
 * bridge classes. AOT resolves method refs statically, so a missing descriptor is
 * a runtime NoSuchMethodError with no stack trace worth reading.
 *
 * usage: java -cp asm.jar:. CheckLwjglRefs <bridge classes dir> <refs.txt>
 */
import org.objectweb.asm.*;
import java.io.*;
import java.util.*;
import java.util.zip.*;

/** Cross-checks MC's constant-pool refs against the compiled shim tree. */
public class CheckLwjglRefs {
    static final Map<String, Set<String>> METHODS = new HashMap<>();
    static final Map<String, Set<String>> FIELDS = new HashMap<>();
    static final Map<String, Boolean> IS_IFACE = new HashMap<>();
    static final Set<String> CLASSES = new HashSet<>();

    static void scan(File dir, String prefix, Map<String, Set<String>> methods, Map<String, Set<String>> fields,
                     Set<String> classes, Map<String, Boolean> ifaces) throws IOException {
        File[] fs = dir.listFiles();
        if (fs == null) return;
        for (File f : fs) {
            if (f.isDirectory()) { scan(f, prefix + f.getName() + "/", methods, fields, classes, ifaces); continue; }
            if (!f.getName().endsWith(".class")) continue;
            String name = prefix + f.getName().substring(0, f.getName().length() - 6);
            ClassReader cr = new ClassReader(new FileInputStream(f));
            classes.add(name);
            ifaces.put(name, (cr.getAccess() & Opcodes.ACC_INTERFACE) != 0);
            Set<String> ms = new HashSet<>();
            Set<String> fds = new HashSet<>();
            cr.accept(new ClassVisitor(Opcodes.ASM9) {
                public MethodVisitor visitMethod(int acc, String n, String d, String s, String[] e) {
                    ms.add(n + d); return null;
                }
                public FieldVisitor visitField(int acc, String n, String d, String s, Object v) {
                    fds.add(n + " " + d); return null;
                }
            }, ClassReader.SKIP_CODE | ClassReader.SKIP_DEBUG);
            methods.put(name, ms);
            fields.put(name, fds);
        }
    }

    public static void main(String[] a) throws Exception {
        scan(new File(a[0]), "", METHODS, FIELDS, CLASSES, IS_IFACE);
        BufferedReader r = new BufferedReader(new FileReader(a[1]));
        String line;
        int checked = 0, missM = 0, missF = 0, missC = 0;
        List<String> missing = new ArrayList<>();
        while ((line = r.readLine()) != null) {
            String[] p = line.split(" ");
            if (p.length < 2 || p[1].startsWith("java/") || p[1].startsWith("javax/")) continue;
            if (!p[1].startsWith("org/lwjgl")) continue;
            checked++;
            String owner = p[1];
            if (p[0].equals("M")) {
                Set<String> ms = METHODS.get(owner);
                String key = p[2] + p[3];
                if (ms == null || !ms.contains(key)) { missM++; missing.add("M " + owner + "." + p[2] + p[3]); }
            } else if (p[0].equals("F")) {
                Set<String> fs = FIELDS.get(owner);
                String key = p[2] + " " + p[3];
                if (fs == null || !fs.contains(key)) { missF++; missing.add("F " + owner + "." + p[2] + " " + p[3]); }
            } else {
                if (!CLASSES.contains(owner)) { missC++; missing.add(p[0] + " " + owner + " (class missing)"); }
                else if (p[0].equals("I") && Boolean.FALSE.equals(IS_IFACE.get(owner))) { missC++; missing.add("I " + owner + " (should be interface)"); }
            }
        }
        System.out.println("checked=" + checked + " missingMethod=" + missM + " missingField=" + missF + " missingClass=" + missC);
        for (String s : missing) System.out.println("  " + s);
    }
}
