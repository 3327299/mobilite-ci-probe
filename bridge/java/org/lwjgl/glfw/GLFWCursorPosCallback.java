package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWCursorPosCallback implements GLFWCursorPosCallbackI {

    private final GLFWCursorPosCallbackI delegate;

    public GLFWCursorPosCallback() {
        this.delegate = null;
    }

    public GLFWCursorPosCallback(GLFWCursorPosCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWCursorPosCallback create(GLFWCursorPosCallbackI delegate) {
        return new GLFWCursorPosCallback(delegate);
    }

    public GLFWCursorPosCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, double xpos, double ypos) {
        if (delegate != null) {
            delegate.invoke(window, xpos, ypos);
        }
    }

    public void free() { }

    public void close() { }
}
