// Direct MobiVM API driver. Two modes:
//
//   build:   <robovm.xml> <aot-input-dir> <work-dir> <bin-out-file>
//            Runs AppCompiler.build() and copies the linked Mach-O to <bin-out-file>.
//            Never calls install(), so none of the Xcode post-steps run
//            (generateDsym / strip -x / bitcode_strip). Use this when
//            robovmInstall leaves behind an empty framework shell.
//
//   install: <robovm.xml> <aot-input-dir> <install-dir>
//            Runs build() then install() — the same path as robovmInstall, useful
//            for seeing exactly which post-step throws.
//
// Facts this relies on (robovm-gradle-plugin 2.3.26, decompiled):
//   - AppCompiler.compile() is private; build() is the public entry point.
//   - AbstractTarget.archive() throws UnsupportedOperationException, so createIPA
//     can never work for framework targets.
//   - ConsoleLogger requires a boolean argument.
//
// Exit codes: 0 ok, 2 bad input / no RoboVM home, 3 config or target init, 4 build.

import java.io.File;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

import org.robovm.compiler.AppCompiler;
import org.robovm.compiler.config.Config;
import org.robovm.compiler.config.Config.Home;

public final class MakeFramework {

    private static void listTree(File dir, int depth, String prefix) {
        File[] children = dir.listFiles();
        if (children == null) return;
        Arrays.sort(children);
        for (File child : children) {
            System.out.println(prefix + child.getName() + (child.isDirectory() ? "/" : " (" + child.length() + " bytes)"));
            if (child.isDirectory() && depth > 1) {
                listTree(child, depth - 1, prefix + "  ");
            }
        }
    }

    private static List<File> collectJars(File dir) {
        List<File> jars = new ArrayList<>();
        File[] files = dir.listFiles();
        if (files == null) return jars;
        Arrays.sort(files);
        for (File f : files) {
            if (f.isFile() && f.getName().endsWith(".jar")) jars.add(f);
        }
        return jars;
    }

    private static Home resolveHome() {
        Home home = Home.suggestDevHome();
        if (home != null) return home;
        String envHome = System.getenv("ROBOVM_HOME");
        if (envHome != null && !envHome.isEmpty()) return new Home(new File(envHome));
        return null;
    }

    public static void main(String[] args) {
        boolean buildOnly = args.length == 4;
        if (args.length != 3 && !buildOnly) {
            System.err.println("usage: MakeFramework <robovm.xml> <aot-input-dir> <install-dir>");
            System.err.println("       MakeFramework <robovm.xml> <aot-input-dir> <work-dir> <bin-out-file>");
            System.exit(2);
        }

        File configXml = new File(args[0]).getAbsoluteFile();
        File aotInputDir = new File(args[1]).getAbsoluteFile();
        File outDir = new File(args[2]).getAbsoluteFile();
        File binOut = buildOnly ? new File(args[3]).getAbsoluteFile() : null;

        if (!configXml.isFile()) {
            System.err.println("missing config: " + configXml);
            System.exit(2);
        }
        if (!aotInputDir.isDirectory()) {
            System.err.println("missing aot input dir: " + aotInputDir);
            System.exit(2);
        }
        outDir.mkdirs();

        Home home = resolveHome();
        if (home == null) {
            System.err.println("no RoboVM home found; set ROBOVM_HOME");
            System.exit(2);
        }
        System.out.println("robovm home  = " + home.getHomeDir() + " (dev=" + home.isDev() + ")");

        List<File> jars = collectJars(aotInputDir);
        System.out.println("aot jars     = " + jars.size() + " in " + aotInputDir);
        if (jars.isEmpty()) {
            System.err.println("no jars in " + aotInputDir);
            System.exit(2);
        }

        Config config = null;
        try {
            Config.Builder builder = new Config.Builder();
            builder.logger(new org.robovm.compiler.log.ConsoleLogger(false));
            builder.read(configXml);
            builder.home(home);
            builder.installDir(outDir);
            builder.tmpDir(new File(outDir, ".aot-tmp"));
            builder.cacheDir(new File(outDir, ".aot-cache"));
            builder.skipInstall(buildOnly);
            builder.skipLinking(false);
            for (File jar : jars) builder.addClasspathEntry(jar);
            config = builder.build();
        } catch (Throwable t) {
            System.err.println("config/target init failed: " + t);
            t.printStackTrace();
            System.exit(3);
        }

        System.out.println("target type  = " + config.getTarget().getType());
        System.out.println("target class = " + config.getTarget().getClass().getName());
        System.out.println("archs        = " + config.getArchs());
        System.out.println("slice arch   = " + config.getArch());
        System.out.println("executable   = " + config.getExecutableName());
        System.out.println("image name   = " + config.getImageName());
        System.out.println("install dir  = " + config.getInstallDir());
        System.out.println("tmp dir      = " + config.getTmpDir());

        try {
            AppCompiler compiler = new AppCompiler(config);
            System.out.println("[make-framework] build() start");
            compiler.build();
            System.out.println("[make-framework] build() done; tmp dir:");
            listTree(config.getTmpDir(), 2, "  ");

            File linked = new File(config.getTmpDir(), config.getExecutableName());
            System.out.println("[make-framework] linked binary: " + linked
                    + " exists=" + linked.isFile()
                    + (linked.isFile() ? " size=" + linked.length() : ""));

            if (buildOnly) {
                if (!linked.isFile()) {
                    System.err.println("[make-framework] build() finished but " + linked + " is missing");
                    System.exit(4);
                }
                binOut.getParentFile().mkdirs();
                Files.copy(linked.toPath(), binOut.toPath(), StandardCopyOption.REPLACE_EXISTING);
                System.out.println("[make-framework] copied binary to " + binOut
                        + " (" + binOut.length() + " bytes)");
            } else {
                System.out.println("[make-framework] install() start (post-steps run here)");
                compiler.install();
                System.out.println("[make-framework] install() done; out dir:");
                listTree(outDir, 3, "  ");
            }
        } catch (Throwable t) {
            System.err.println("[make-framework] build failed: " + t);
            t.printStackTrace();
            System.exit(4);
        }

        System.out.println("[make-framework] OK");
    }
}
