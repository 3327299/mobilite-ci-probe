package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWWindowPosCallback implements GLFWWindowPosCallbackI {

    private final GLFWWindowPosCallbackI delegate;

    public GLFWWindowPosCallback() {
        this.delegate = null;
    }

    public GLFWWindowPosCallback(GLFWWindowPosCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWWindowPosCallback create(GLFWWindowPosCallbackI delegate) {
        return new GLFWWindowPosCallback(delegate);
    }

    public GLFWWindowPosCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, int xpos, int ypos) {
        if (delegate != null) {
            delegate.invoke(window, xpos, ypos);
        }
    }

    public void free() { }

    public void close() { }
}
