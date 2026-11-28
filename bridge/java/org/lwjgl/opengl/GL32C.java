package org.lwjgl.opengl;

public final class GL32C {

    public static void glBindBuffer(int target, int buffer) {
        GLCore.n_glBindBuffer(target, buffer);
    }

    public static void glBufferData(int target, long size, int usage) {
        GLCore.BUFFER_BYTES.put(Integer.valueOf(target), Integer.valueOf((int) size));
        GLCore.n_glBufferData(target, size, 0L, usage);
    }

    public static void glBeginQuery(int target, int id) {
        GLCore.n_glBeginQuery(target, id);
    }

    public static void glEndQuery(int target) {
        GLCore.n_glEndQuery(target);
    }

    public static int glGenQueries() {
        int[] ids = new int[1];
        GLCore.n_glGenQueries(1, GLCore.a(ids));
        return ids[0];
    }

    public static void glDeleteQueries(int id) {
        int[] ids = new int[] { id };
        GLCore.n_glDeleteQueries(1, GLCore.a(ids));
    }

    public static int glGetQueryObjecti(int id, int pname) {
        int[] v = new int[1];
        GLCore.n_glGetQueryObjectuiv(id, pname, GLCore.a(v));
        return v[0];
    }

    private GL32C() { }
}
