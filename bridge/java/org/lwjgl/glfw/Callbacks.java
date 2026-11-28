package org.lwjgl.glfw;

public final class Callbacks {

    /** GLFW keeps no per-window callback state here, nothing to release. */
    public static void glfwFreeCallbacks(long window) { }

    private Callbacks() { }
}
