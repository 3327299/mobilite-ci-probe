package org.lwjgl.opengl;

public final class GL14 {

    public static void glBlendEquation(int mode) {
        GLCore.n_glBlendEquation(mode);
    }

    public static void glBlendFuncSeparate(int srcRgb, int dstRgb, int srcAlpha, int dstAlpha) {
        GLCore.n_glBlendFuncSeparate(srcRgb, dstRgb, srcAlpha, dstAlpha);
    }

    private GL14() { }
}
