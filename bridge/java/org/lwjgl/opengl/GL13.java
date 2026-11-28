package org.lwjgl.opengl;

public final class GL13 {

    public static void glActiveTexture(int texture) {
        GLCore.n_glActiveTexture(texture);
    }

    private GL13() { }
}
