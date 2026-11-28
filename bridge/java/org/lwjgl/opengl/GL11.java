package org.lwjgl.opengl;

import java.nio.ByteBuffer;
import java.nio.IntBuffer;

import org.lwjgl.MobiShim;

/** Desktop GL 1.1 entry points MC uses, mapped onto OpenGL ES. */
public final class GL11 {

    public static final int GL_VENDOR = 0x1F00;
    public static final int GL_VERSION = 0x1F02;

    public static int glGenTextures() {
        int[] ids = new int[1];
        GLCore.n_glGenTextures(1, GLCore.a(ids));
        return ids[0];
    }

    public static void glGenTextures(int[] textures) {
        GLCore.n_glGenTextures(textures.length, GLCore.a(textures));
    }

    public static void glDeleteTextures(int texture) {
        int[] ids = new int[] { texture };
        GLCore.n_glDeleteTextures(1, GLCore.a(ids));
    }

    public static void glDeleteTextures(int[] textures) {
        GLCore.n_glDeleteTextures(textures.length, GLCore.a(textures));
    }

    public static void glBindTexture(int target, int texture) {
        GLCore.n_glBindTexture(target, texture);
    }

    public static void glBlendFunc(int sfactor, int dfactor) {
        GLCore.n_glBlendFunc(sfactor, dfactor);
    }

    public static void glClearColor(float r, float g, float b, float a) {
        GLCore.n_glClearColor(r, g, b, a);
    }

    /** ES has no double variant; the depth range is the same window either way. */
    public static void glClearDepth(double depth) {
        GLCore.n_glClearDepthf((float) depth);
    }

    public static void glClear(int mask) {
        GLCore.n_glClear(mask);
    }

    public static void glClearStencil(int s) {
        GLCore.n_glClearStencil(s);
    }

    public static void glColorMask(boolean r, boolean g, boolean b, boolean a) {
        GLCore.n_glColorMask(r, g, b, a);
    }

    public static void glDepthFunc(int func) {
        GLCore.n_glDepthFunc(func);
    }

    public static void glDepthMask(boolean flag) {
        GLCore.n_glDepthMask(flag);
    }

    public static void glDisable(int cap) {
        GLCore.n_glDisable(cap);
    }

    public static void glEnable(int cap) {
        GLCore.n_glEnable(cap);
    }

    public static int glGetError() {
        return GLCore.n_glGetError();
    }

    public static int glGetInteger(int pname) {
        int[] v = new int[1];
        GLCore.n_glGetIntegerv(pname, GLCore.a(v));
        return v[0];
    }

    public static String glGetString(int name) {
        long p = GLCore.n_glString(name);
        return p == 0L ? null : org.lwjgl.system.MemoryUtil.memUTF8(p);
    }

    public static void glPixelStorei(int pname, int param) {
        GLCore.n_glPixelStorei(pname, param);
    }

    public static void glPolygonOffset(float factor, float units) {
        GLCore.n_glPolygonOffset(factor, units);
    }

    public static void glStencilFunc(int func, int ref, int mask) {
        GLCore.n_glStencilFunc(func, ref, mask);
    }

    public static void glStencilMask(int mask) {
        GLCore.n_glStencilMask(mask);
    }

    public static void glStencilOp(int sfail, int dpfail, int dppass) {
        GLCore.n_glStencilOp(sfail, dpfail, dppass);
    }

    public static void glTexParameterf(int target, int pname, float param) {
        GLCore.n_glTexParameterf(target, pname, param);
    }

    public static void glTexParameteri(int target, int pname, int param) {
        GLCore.n_glTexParameteri(target, pname, param);
    }

    public static void glTexImage2D(int target, int level, int internalformat, int width,
            int height, int border, int format, int type, IntBuffer pixels) {
        GLCore.n_glTexImage2D(target, level, internalformat, width, height, border, format, type,
                GLCore.p(pixels));
    }

    public static void glTexSubImage2D(int target, int level, int xoffset, int yoffset,
            int width, int height, int format, int type, long pixels) {
        GLCore.n_glTexSubImage2D(target, level, xoffset, yoffset, width, height, format, type, pixels);
    }

    public static void glTexSubImage2D(int target, int level, int xoffset, int yoffset,
            int width, int height, int format, int type, IntBuffer pixels) {
        GLCore.n_glTexSubImage2D(target, level, xoffset, yoffset, width, height, format, type,
                GLCore.p(pixels));
    }

    public static void glReadPixels(int x, int y, int width, int height, int format, int type, long pixels) {
        GLCore.n_glReadPixels(x, y, width, height, format, type, pixels);
    }

    public static void glReadPixels(int x, int y, int width, int height, int format, int type, ByteBuffer pixels) {
        GLCore.n_glReadPixels(x, y, width, height, format, type, GLCore.p(pixels));
    }

    public static void glDrawElements(int mode, int count, int type, long indices) {
        GLCore.n_glDrawElements(mode, count, type, indices);
    }

    public static void glViewport(int x, int y, int width, int height) {
        GLCore.n_glViewport(x, y, width, height);
    }

    // ---- desktop-only, no ES equivalent ----

    public static void glDrawPixels(int width, int height, int format, int type, long pixels) {
        throw MobiShim.nyi("GL11.glDrawPixels");
    }

    public static void glGetTexImage(int target, int level, int format, int type, long pixels) {
        throw MobiShim.nyi("GL11.glGetTexImage");
    }

    public static int glGetTexLevelParameteri(int target, int level, int pname) {
        throw MobiShim.nyi("GL11.glGetTexLevelParameteri");
    }

    public static void glLogicOp(int opcode) {
        MobiShim.warn("GL11.glLogicOp ignored (no ES equivalent)");
    }

    public static void glPolygonMode(int face, int mode) {
        MobiShim.warn("GL11.glPolygonMode ignored (no ES equivalent)");
    }

    private GL11() { }
}
