package org.lwjgl.opengl;

public final class GL20C {

    /** Narrow variant MC calls when it passes pointers instead of strings. */
    public static void nglShaderSource(int shader, int count, long strings, long lengths) {
        GLCore.n_glShaderSource(shader, count, strings, lengths);
    }

    private GL20C() { }
}
