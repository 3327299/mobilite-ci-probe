package org.lwjgl.opengl;

import java.nio.ByteBuffer;
import java.nio.FloatBuffer;
import java.nio.IntBuffer;
import java.util.HashMap;

import org.lwjgl.MobiShim;
import org.robovm.rt.VM;
import org.robovm.rt.bro.annotation.Bridge;

/**
 * The one place that actually talks to OpenGL ES.
 *
 * Rules:
 *   - every @Bridge method takes only int/long/float: pointers are passed as
 *     raw addresses (buffers -> MemoryUtil.memAddress, arrays -> VM.getArrayValuesAddress)
 *   - optional = true: if iOS does not export the symbol the build still links,
 *     and the call fails at the call site instead of at build time
 *   - desktop-only entry points (glDrawPixels / glLogicOp / glPolygonMode ...)
 *     are not silently dropped: they call MobiShim.nyi so a hit is visible
 */
public final class GLCore {

    // ---- address helpers ----

    public static long p(ByteBuffer b) {
        return b == null ? 0L : org.lwjgl.system.MemoryUtil.memAddress(b);
    }

    public static long p(IntBuffer b) {
        return b == null ? 0L : direct(b) + b.position() * 4L;
    }

    public static long p(FloatBuffer b) {
        return b == null ? 0L : direct(b) + b.position() * 4L;
    }

    /**
     * Every direct buffer in RoboVM implements sun.nio.ch.DirectBuffer, view
     * buffers included, so address() is the only thing needed to hand a buffer
     * to OpenGL ES. A non-direct buffer cannot be mapped and says so instead of
     * silently returning 0.
     */
    private static long direct(java.nio.Buffer b) {
        if (b instanceof sun.nio.ch.DirectBuffer) {
            return ((sun.nio.ch.DirectBuffer) b).address();
        }
        throw new IllegalStateException("non-direct buffer passed to GL: " + b.getClass().getName());
    }

    public static long a(int[] arr) {
        return arr == null ? 0L : VM.getArrayValuesAddress(arr);
    }

    public static long a(float[] arr) {
        return arr == null ? 0L : VM.getArrayValuesAddress(arr);
    }

    // ---- buffers we must remember sizes of (ES has no glMapBuffer) ----

    static final HashMap<Integer, Integer> BUFFER_BYTES = new HashMap<Integer, Integer>();

    // ---------------- ES2 / ES3 bridges ----------------

    @Bridge(symbol = "glActiveTexture", optional = true)
    static native void n_glActiveTexture(int texture);

    @Bridge(symbol = "glBindTexture", optional = true)
    static native void n_glBindTexture(int target, int texture);

    @Bridge(symbol = "glBlendFunc", optional = true)
    static native void n_glBlendFunc(int sfactor, int dfactor);

    @Bridge(symbol = "glBlendEquation", optional = true)
    static native void n_glBlendEquation(int mode);

    @Bridge(symbol = "glBlendFuncSeparate", optional = true)
    static native void n_glBlendFuncSeparate(int srgb, int drgb, int sa, int da);

    @Bridge(symbol = "glClear", optional = true)
    static native void n_glClear(int mask);

    @Bridge(symbol = "glClearColor", optional = true)
    static native void n_glClearColor(float r, float g, float b, float a);

    @Bridge(symbol = "glClearDepthf", optional = true)
    static native void n_glClearDepthf(float depth);

    @Bridge(symbol = "glClearStencil", optional = true)
    static native void n_glClearStencil(int s);

    @Bridge(symbol = "glColorMask", optional = true)
    static native void n_glColorMask(boolean r, boolean g, boolean b, boolean a);

    @Bridge(symbol = "glDepthFunc", optional = true)
    static native void n_glDepthFunc(int func);

    @Bridge(symbol = "glDepthMask", optional = true)
    static native void n_glDepthMask(boolean flag);

    @Bridge(symbol = "glDisable", optional = true)
    static native void n_glDisable(int cap);

    @Bridge(symbol = "glEnable", optional = true)
    static native void n_glEnable(int cap);

    @Bridge(symbol = "glGetError", optional = true)
    static native int n_glGetError();

    @Bridge(symbol = "glGetIntegerv", optional = true)
    static native void n_glGetIntegerv(int pname, long params);

    @Bridge(symbol = "glGetString", optional = true)
    static native long n_glString(int name);

    @Bridge(symbol = "glPixelStorei", optional = true)
    static native void n_glPixelStorei(int pname, int param);

    @Bridge(symbol = "glPolygonOffset", optional = true)
    static native void n_glPolygonOffset(float factor, float units);

    @Bridge(symbol = "glReadPixels", optional = true)
    static native void n_glReadPixels(int x, int y, int w, int h, int format, int type, long pixels);

    @Bridge(symbol = "glScissor", optional = true)
    static native void n_glScissor(int x, int y, int w, int h);

    @Bridge(symbol = "glStencilFunc", optional = true)
    static native void n_glStencilFunc(int func, int ref, int mask);

    @Bridge(symbol = "glStencilMask", optional = true)
    static native void n_glStencilMask(int mask);

    @Bridge(symbol = "glStencilOp", optional = true)
    static native void n_glStencilOp(int sfail, int dpfail, int dppass);

    @Bridge(symbol = "glTexImage2D", optional = true)
    static native void n_glTexImage2D(int target, int level, int internalformat,
            int width, int height, int border, int format, int type, long pixels);

    @Bridge(symbol = "glTexSubImage2D", optional = true)
    static native void n_glTexSubImage2D(int target, int level, int xoff, int yoff,
            int width, int height, int format, int type, long pixels);

    @Bridge(symbol = "glTexParameterf", optional = true)
    static native void n_glTexParameterf(int target, int pname, float param);

    @Bridge(symbol = "glTexParameteri", optional = true)
    static native void n_glTexParameteri(int target, int pname, int param);

    @Bridge(symbol = "glViewport", optional = true)
    static native void n_glViewport(int x, int y, int w, int h);

    @Bridge(symbol = "glGenTextures", optional = true)
    static native void n_glGenTextures(int n, long textures);

    @Bridge(symbol = "glDeleteTextures", optional = true)
    static native void n_glDeleteTextures(int n, long textures);

    @Bridge(symbol = "glDrawElements", optional = true)
    static native void n_glDrawElements(int mode, int count, int type, long indices);

    @Bridge(symbol = "glDrawArrays", optional = true)
    static native void n_glDrawArrays(int mode, int first, int count);

    // ---- buffers / queries / vaos (ES3) ----

    @Bridge(symbol = "glBindBuffer", optional = true)
    static native void n_glBindBuffer(int target, int buffer);

    @Bridge(symbol = "glGenBuffers", optional = true)
    static native void n_glGenBuffers(int n, long buffers);

    @Bridge(symbol = "glDeleteBuffers", optional = true)
    static native void n_glDeleteBuffers(int n, long buffers);

    @Bridge(symbol = "glBufferData", optional = true)
    static native void n_glBufferData(int target, long size, long data, int usage);

    @Bridge(symbol = "glBufferSubData", optional = true)
    static native void n_glBufferSubData(int target, long offset, long size, long data);

    @Bridge(symbol = "glMapBufferRange", optional = true)
    static native long n_glMapBufferRange(int target, long offset, long length, int access);

    @Bridge(symbol = "glUnmapBuffer", optional = true)
    static native boolean n_glUnmapBuffer(int target);

    @Bridge(symbol = "glVertexAttribPointer", optional = true)
    static native void n_glVertexAttribPointer(int index, int size, int type, boolean normalized,
            int stride, long pointer);

    @Bridge(symbol = "glEnableVertexAttribArray", optional = true)
    static native void n_glEnableVertexAttribArray(int index);

    @Bridge(symbol = "glDisableVertexAttribArray", optional = true)
    static native void n_glDisableVertexAttribArray(int index);

    @Bridge(symbol = "glVertexAttribIPointer", optional = true)
    static native void n_glVertexAttribIPointer(int index, int size, int type, int stride, long pointer);

    @Bridge(symbol = "glBindVertexArray", optional = true)
    static native void n_glBindVertexArray(int array);

    @Bridge(symbol = "glGenVertexArrays", optional = true)
    static native void n_glGenVertexArrays(int n, long arrays);

    @Bridge(symbol = "glDeleteVertexArrays", optional = true)
    static native void n_glDeleteVertexArrays(int n, long arrays);

    @Bridge(symbol = "glGenQueries", optional = true)
    static native void n_glGenQueries(int n, long ids);

    @Bridge(symbol = "glDeleteQueries", optional = true)
    static native void n_glDeleteQueries(int n, long ids);

    @Bridge(symbol = "glBeginQuery", optional = true)
    static native void n_glBeginQuery(int target, int id);

    @Bridge(symbol = "glEndQuery", optional = true)
    static native void n_glEndQuery(int target);

    @Bridge(symbol = "glGetQueryObjectuiv", optional = true)
    static native void n_glGetQueryObjectuiv(int id, int pname, long params);

    @Bridge(symbol = "glFenceSync", optional = true)
    static native long n_glFenceSync(int condition, int flags);

    @Bridge(symbol = "glClientWaitSync", optional = true)
    static native int n_glClientWaitSync(long sync, int flags, long timeout);

    @Bridge(symbol = "glDeleteSync", optional = true)
    static native void n_glDeleteSync(long sync);

    // ---- shaders / programs ----

    @Bridge(symbol = "glCreateShader", optional = true)
    static native int n_glCreateShader(int type);

    @Bridge(symbol = "glCreateProgram", optional = true)
    static native int n_glCreateProgram();

    @Bridge(symbol = "glShaderSource", optional = true)
    static native void n_glShaderSource(int shader, int count, long strings, long lengths);

    @Bridge(symbol = "glCompileShader", optional = true)
    static native void n_glCompileShader(int shader);

    @Bridge(symbol = "glAttachShader", optional = true)
    static native void n_glAttachShader(int program, int shader);

    @Bridge(symbol = "glLinkProgram", optional = true)
    static native void n_glLinkProgram(int program);

    @Bridge(symbol = "glUseProgram", optional = true)
    static native void n_glUseProgram(int program);

    @Bridge(symbol = "glDeleteShader", optional = true)
    static native void n_glDeleteShader(int shader);

    @Bridge(symbol = "glDeleteProgram", optional = true)
    static native void n_glDeleteProgram(int program);

    @Bridge(symbol = "glGetShaderiv", optional = true)
    static native void n_glGetShaderiv(int shader, int pname, long params);

    @Bridge(symbol = "glGetProgramiv", optional = true)
    static native void n_glGetProgramiv(int program, int pname, long params);

    @Bridge(symbol = "glGetShaderInfoLog", optional = true)
    static native void n_glGetShaderInfoLog(int shader, int maxLength, long length, long log);

    @Bridge(symbol = "glGetProgramInfoLog", optional = true)
    static native void n_glGetProgramInfoLog(int program, int maxLength, long length, long log);

    @Bridge(symbol = "glBindAttribLocation", optional = true)
    static native void n_glBindAttribLocation(int program, int index, long name);

    @Bridge(symbol = "glGetAttribLocation", optional = true)
    static native int n_glGetAttribLocation(int program, long name);

    @Bridge(symbol = "glGetUniformLocation", optional = true)
    static native int n_glGetUniformLocation(int program, long name);

    @Bridge(symbol = "glUniform1i", optional = true)
    static native void n_glUniform1i(int location, int v0);

    @Bridge(symbol = "glUniform1fv", optional = true)
    static native void n_glUniform1fv(int location, int count, long value);

    @Bridge(symbol = "glUniform2fv", optional = true)
    static native void n_glUniform2fv(int location, int count, long value);

    @Bridge(symbol = "glUniform3fv", optional = true)
    static native void n_glUniform3fv(int location, int count, long value);

    @Bridge(symbol = "glUniform4fv", optional = true)
    static native void n_glUniform4fv(int location, int count, long value);

    @Bridge(symbol = "glUniform1iv", optional = true)
    static native void n_glUniform1iv(int location, int count, long value);

    @Bridge(symbol = "glUniform2iv", optional = true)
    static native void n_glUniform2iv(int location, int count, long value);

    @Bridge(symbol = "glUniform3iv", optional = true)
    static native void n_glUniform3iv(int location, int count, long value);

    @Bridge(symbol = "glUniform4iv", optional = true)
    static native void n_glUniform4iv(int location, int count, long value);

    @Bridge(symbol = "glUniformMatrix2fv", optional = true)
    static native void n_glUniformMatrix2fv(int location, int count, boolean transpose, long value);

    @Bridge(symbol = "glUniformMatrix3fv", optional = true)
    static native void n_glUniformMatrix3fv(int location, int count, boolean transpose, long value);

    @Bridge(symbol = "glUniformMatrix4fv", optional = true)
    static native void n_glUniformMatrix4fv(int location, int count, boolean transpose, long value);

    // ---- framebuffers ----

    @Bridge(symbol = "glBindFramebuffer", optional = true)
    static native void n_glBindFramebuffer(int target, int fb);

    @Bridge(symbol = "glGenFramebuffers", optional = true)
    static native void n_glGenFramebuffers(int n, long ids);

    @Bridge(symbol = "glDeleteFramebuffers", optional = true)
    static native void n_glDeleteFramebuffers(int n, long ids);

    @Bridge(symbol = "glCheckFramebufferStatus", optional = true)
    static native int n_glCheckFramebufferStatus(int target);

    @Bridge(symbol = "glFramebufferTexture2D", optional = true)
    static native void n_glFramebufferTexture2D(int target, int attachment, int textarget, int texture, int level);

    @Bridge(symbol = "glFramebufferRenderbuffer", optional = true)
    static native void n_glFramebufferRenderbuffer(int target, int attachment, int renderbuffertarget, int rb);

    @Bridge(symbol = "glBindRenderbuffer", optional = true)
    static native void n_glBindRenderbuffer(int target, int rb);

    @Bridge(symbol = "glGenRenderbuffers", optional = true)
    static native void n_glGenRenderbuffers(int n, long ids);

    @Bridge(symbol = "glDeleteRenderbuffers", optional = true)
    static native void n_glDeleteRenderbuffers(int n, long ids);

    @Bridge(symbol = "glRenderbufferStorage", optional = true)
    static native void n_glRenderbufferStorage(int target, int format, int w, int h);

    @Bridge(symbol = "glBlitFramebuffer", optional = true)
    static native void n_glBlitFramebuffer(int srcX0, int srcY0, int srcX1, int srcY1,
            int dstX0, int dstY0, int dstX1, int dstY1, int mask, int filter);

    @Bridge(symbol = "glCopyTexSubImage2D", optional = true)
    static native void n_glCopyTexSubImage2D(int target, int level, int xoff, int yoff,
            int x, int y, int w, int h);

    // ---- scratch helpers used by the wrappers ----

    public static int[] one() {
        return new int[1];
    }

    private GLCore() { }
}
