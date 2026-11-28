package org.lwjgl.opengl;

public final class GL32 {

    public static long glFenceSync(int condition, int flags) {
        return GLCore.n_glFenceSync(condition, flags);
    }

    public static int glClientWaitSync(long sync, int flags, long timeout) {
        return GLCore.n_glClientWaitSync(sync, flags, timeout);
    }

    public static void glDeleteSync(long sync) {
        GLCore.n_glDeleteSync(sync);
    }

    private GL32() { }
}
