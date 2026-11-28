package org.lwjgl.opengl;

import java.nio.ByteBuffer;

import org.lwjgl.system.MemoryUtil;

public final class GL30 {

    public static void glBindFramebuffer(int target, int framebuffer) {
        GLCore.n_glBindFramebuffer(target, framebuffer);
    }

    public static int glGenFramebuffers() {
        int[] ids = new int[1];
        GLCore.n_glGenFramebuffers(1, GLCore.a(ids));
        return ids[0];
    }

    public static void glDeleteFramebuffers(int framebuffer) {
        int[] ids = new int[] { framebuffer };
        GLCore.n_glDeleteFramebuffers(1, GLCore.a(ids));
    }

    public static int glCheckFramebufferStatus(int target) {
        return GLCore.n_glCheckFramebufferStatus(target);
    }

    public static void glFramebufferTexture2D(int target, int attachment, int textarget,
            int texture, int level) {
        GLCore.n_glFramebufferTexture2D(target, attachment, textarget, texture, level);
    }

    public static void glFramebufferRenderbuffer(int target, int attachment, int renderbuffertarget,
            int renderbuffer) {
        GLCore.n_glFramebufferRenderbuffer(target, attachment, renderbuffertarget, renderbuffer);
    }

    public static void glBindRenderbuffer(int target, int renderbuffer) {
        GLCore.n_glBindRenderbuffer(target, renderbuffer);
    }

    public static int glGenRenderbuffers() {
        int[] ids = new int[1];
        GLCore.n_glGenRenderbuffers(1, GLCore.a(ids));
        return ids[0];
    }

    public static void glDeleteRenderbuffers(int renderbuffer) {
        int[] ids = new int[] { renderbuffer };
        GLCore.n_glDeleteRenderbuffers(1, GLCore.a(ids));
    }

    public static void glRenderbufferStorage(int target, int format, int width, int height) {
        GLCore.n_glRenderbufferStorage(target, format, width, height);
    }

    public static void glBlitFramebuffer(int srcX0, int srcY0, int srcX1, int srcY1,
            int dstX0, int dstY0, int dstX1, int dstY1, int mask, int filter) {
        GLCore.n_glBlitFramebuffer(srcX0, srcY0, srcX1, srcY1, dstX0, dstY0, dstX1, dstY1, mask, filter);
    }

    public static int glGenVertexArrays() {
        int[] ids = new int[1];
        GLCore.n_glGenVertexArrays(1, GLCore.a(ids));
        return ids[0];
    }

    public static void glBindVertexArray(int array) {
        GLCore.n_glBindVertexArray(array);
    }

    public static void glDeleteVertexArrays(int array) {
        int[] ids = new int[] { array };
        GLCore.n_glDeleteVertexArrays(1, GLCore.a(ids));
    }

    public static void glVertexAttribIPointer(int index, int size, int type, int stride, long pointer) {
        GLCore.n_glVertexAttribIPointer(index, size, type, stride, pointer);
    }

    public static ByteBuffer glMapBufferRange(int target, long offset, long length, int access) {
        long p = GLCore.n_glMapBufferRange(target, offset, length, access);
        return p == 0L ? null : MemoryUtil.memByteBuffer(p, (int) length);
    }

    private GL30() { }
}
