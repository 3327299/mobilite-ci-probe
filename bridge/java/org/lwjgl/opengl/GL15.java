package org.lwjgl.opengl;

import java.nio.ByteBuffer;

import org.lwjgl.MobiShim;

public final class GL15 {

    public static void glBindBuffer(int target, int buffer) {
        GLCore.n_glBindBuffer(target, buffer);
    }

    public static int glGenBuffers() {
        int[] ids = new int[1];
        GLCore.n_glGenBuffers(1, GLCore.a(ids));
        return ids[0];
    }

    public static void glDeleteBuffers(int buffer) {
        int[] ids = new int[] { buffer };
        GLCore.n_glDeleteBuffers(1, GLCore.a(ids));
    }

    public static void glBufferData(int target, long size, int usage) {
        GLCore.BUFFER_BYTES.put(Integer.valueOf(target), Integer.valueOf((int) size));
        GLCore.n_glBufferData(target, size, 0L, usage);
    }

    public static void glBufferData(int target, ByteBuffer data, int usage) {
        GLCore.BUFFER_BYTES.put(Integer.valueOf(target), Integer.valueOf(data.remaining()));
        GLCore.n_glBufferData(target, data.remaining(), GLCore.p(data), usage);
    }

    public static void glBufferSubData(int target, long offset, ByteBuffer data) {
        GLCore.n_glBufferSubData(target, offset, data.remaining(), GLCore.p(data));
    }

    /** ES only has glMapBufferRange; the size comes from the last glBufferData. */
    public static ByteBuffer glMapBuffer(int target, int access) {
        Integer size = GLCore.BUFFER_BYTES.get(Integer.valueOf(target));
        if (size == null) {
            throw MobiShim.nyi("GL15.glMapBuffer(target=" + target + ") without a known size");
        }
        long p = GLCore.n_glMapBufferRange(target, 0L, size.intValue(), access);
        return p == 0L ? null : org.lwjgl.system.MemoryUtil.memByteBuffer(p, size.intValue());
    }

    public static boolean glUnmapBuffer(int target) {
        return GLCore.n_glUnmapBuffer(target);
    }

    private GL15() { }
}
