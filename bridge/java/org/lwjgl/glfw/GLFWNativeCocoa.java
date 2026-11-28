package org.lwjgl.glfw;

public final class GLFWNativeCocoa {

    /** No NSWindow exists; callers that need it get 0 and must handle it. */
    public static long glfwGetCocoaWindow(long window) {
        return 0L;
    }

    private GLFWNativeCocoa() { }
}
