package org.lwjgl.opengl;

import java.nio.ByteBuffer;
import java.nio.FloatBuffer;
import java.nio.IntBuffer;

import org.lwjgl.system.MemoryUtil;

public final class GL20 {

    private static final java.util.HashMap<Integer, Integer> SHADER_TYPE =
            new java.util.HashMap<Integer, Integer>();

    public static final int GL_COMPILE_STATUS = 0x8B81;
    public static final int GL_LINK_STATUS = 0x8B82;

    // ---- strings ----

    /** UTF-8 copy of a name, freed right after the call that needs it. */
    static long utf8(CharSequence s) {
        if (s == null) {
            return 0L;
        }
        byte[] bytes = s.toString().getBytes();
        long p = MemoryUtil.nmemAlloc(bytes.length + 1);
        for (int i = 0; i < bytes.length; i++) {
            MemoryUtil.memPutByte(p + i, bytes[i]);
        }
        MemoryUtil.memPutByte(p + bytes.length, (byte) 0);
        return p;
    }

    static void freeUtf8(long p) {
        MemoryUtil.nmemFree(p);
    }

    static String readLog(int shaderOrProgram, boolean program, int maxLength) {
        ByteBuffer log = MemoryUtil.memAlloc(maxLength);
        if (log == null) {
            return "";
        }
        try {
            int[] written = new int[1];
            long writtenPtr = MemoryUtil.nmemAlloc(4);
            try {
                if (program) {
                    GLCore.n_glGetProgramInfoLog(shaderOrProgram, maxLength, writtenPtr, GLCore.p(log));
                } else {
                    GLCore.n_glGetShaderInfoLog(shaderOrProgram, maxLength, writtenPtr, GLCore.p(log));
                }
                int n = MemoryUtil.memGetInt(writtenPtr);
                if (n <= 0) {
                    return "";
                }
                return MemoryUtil.memUTF8(GLCore.p(log));
            } finally {
                MemoryUtil.nmemFree(writtenPtr);
            }
        } finally {
            MemoryUtil.memFree(log);
        }
    }

    // ---- shaders / programs ----

    public static int glCreateShader(int type) {
        int shader = GLCore.n_glCreateShader(type);
        if (shader != 0) {
            SHADER_TYPE.put(Integer.valueOf(shader), Integer.valueOf(type));
        }
        return shader;
    }

    public static int glCreateProgram() {
        return GLCore.n_glCreateProgram();
    }

    /** MC hands us the source string; ES wants a char** plus lengths. */
    public static void glShaderSource(int shader, CharSequence source) {
        Integer type = SHADER_TYPE.get(Integer.valueOf(shader));
        String translated = GlslEs.translate(source, type == null ? GlslEs.GL_VERTEX_SHADER : type.intValue());
        long text = utf8(translated);
        long arr = MemoryUtil.nmemAlloc(8);
        try {
            MemoryUtil.memPutByte(arr, (byte) 0);
            org.robovm.rt.VM.setPointer(arr, text);
            GLCore.n_glShaderSource(shader, 1, arr, 0L);
        } finally {
            MemoryUtil.nmemFree(arr);
            freeUtf8(text);
        }
    }

    public static void glCompileShader(int shader) {
        GLCore.n_glCompileShader(shader);
    }

    public static void glAttachShader(int program, int shader) {
        GLCore.n_glAttachShader(program, shader);
    }

    public static void glLinkProgram(int program) {
        GLCore.n_glLinkProgram(program);
    }

    public static void glUseProgram(int program) {
        GLCore.n_glUseProgram(program);
    }

    public static void glDeleteShader(int shader) {
        SHADER_TYPE.remove(Integer.valueOf(shader));
        GLCore.n_glDeleteShader(shader);
    }

    public static void glDeleteProgram(int program) {
        GLCore.n_glDeleteProgram(program);
    }

    public static int glGetShaderi(int shader, int pname) {
        int[] v = new int[1];
        GLCore.n_glGetShaderiv(shader, pname, GLCore.a(v));
        return v[0];
    }

    public static int glGetProgrami(int program, int pname) {
        int[] v = new int[1];
        GLCore.n_glGetProgramiv(program, pname, GLCore.a(v));
        return v[0];
    }

    public static String glGetShaderInfoLog(int shader, int maxLength) {
        return readLog(shader, false, Math.max(maxLength, 1024));
    }

    public static String glGetProgramInfoLog(int program, int maxLength) {
        return readLog(program, true, Math.max(maxLength, 1024));
    }

    public static void glBindAttribLocation(int program, int index, CharSequence name) {
        long s = utf8(name);
        try {
            GLCore.n_glBindAttribLocation(program, index, s);
        } finally {
            freeUtf8(s);
        }
    }

    public static int glGetAttribLocation(int program, CharSequence name) {
        long s = utf8(name);
        try {
            return GLCore.n_glGetAttribLocation(program, s);
        } finally {
            freeUtf8(s);
        }
    }

    public static int glGetUniformLocation(int program, CharSequence name) {
        long s = utf8(name);
        try {
            return GLCore.n_glGetUniformLocation(program, s);
        } finally {
            freeUtf8(s);
        }
    }

    // ---- uniforms ----

    public static void glUniform1i(int location, int v0) {
        GLCore.n_glUniform1i(location, v0);
    }

    public static void glUniform1fv(int location, FloatBuffer value) {
        GLCore.n_glUniform1fv(location, value.remaining(), GLCore.p(value));
    }

    public static void glUniform2fv(int location, FloatBuffer value) {
        GLCore.n_glUniform2fv(location, value.remaining() / 2, GLCore.p(value));
    }

    public static void glUniform3fv(int location, FloatBuffer value) {
        GLCore.n_glUniform3fv(location, value.remaining() / 3, GLCore.p(value));
    }

    public static void glUniform4fv(int location, FloatBuffer value) {
        GLCore.n_glUniform4fv(location, value.remaining() / 4, GLCore.p(value));
    }

    public static void glUniform1iv(int location, IntBuffer value) {
        GLCore.n_glUniform1iv(location, value.remaining(), GLCore.p(value));
    }

    public static void glUniform2iv(int location, IntBuffer value) {
        GLCore.n_glUniform2iv(location, value.remaining() / 2, GLCore.p(value));
    }

    public static void glUniform3iv(int location, IntBuffer value) {
        GLCore.n_glUniform3iv(location, value.remaining() / 3, GLCore.p(value));
    }

    public static void glUniform4iv(int location, IntBuffer value) {
        GLCore.n_glUniform4iv(location, value.remaining() / 4, GLCore.p(value));
    }

    public static void glUniformMatrix2fv(int location, boolean transpose, FloatBuffer value) {
        GLCore.n_glUniformMatrix2fv(location, value.remaining() / 4, transpose, GLCore.p(value));
    }

    public static void glUniformMatrix3fv(int location, boolean transpose, FloatBuffer value) {
        GLCore.n_glUniformMatrix3fv(location, value.remaining() / 9, transpose, GLCore.p(value));
    }

    public static void glUniformMatrix4fv(int location, boolean transpose, FloatBuffer value) {
        GLCore.n_glUniformMatrix4fv(location, value.remaining() / 16, transpose, GLCore.p(value));
    }

    // ---- misc ----

    public static void glScissor(int x, int y, int width, int height) {
        GLCore.n_glScissor(x, y, width, height);
    }

    public static void glCopyTexSubImage2D(int target, int level, int xoffset, int yoffset,
            int x, int y, int width, int height) {
        GLCore.n_glCopyTexSubImage2D(target, level, xoffset, yoffset, x, y, width, height);
    }

    public static void glEnableVertexAttribArray(int index) {
        GLCore.n_glEnableVertexAttribArray(index);
    }

    public static void glDisableVertexAttribArray(int index) {
        GLCore.n_glDisableVertexAttribArray(index);
    }

    public static void glVertexAttribPointer(int index, int size, int type, boolean normalized,
            int stride, long pointer) {
        GLCore.n_glVertexAttribPointer(index, size, type, normalized, stride, pointer);
    }

    private GL20() { }
}
