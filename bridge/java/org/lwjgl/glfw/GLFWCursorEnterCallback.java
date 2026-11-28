package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWCursorEnterCallback implements GLFWCursorEnterCallbackI {

    private final GLFWCursorEnterCallbackI delegate;

    public GLFWCursorEnterCallback() {
        this.delegate = null;
    }

    public GLFWCursorEnterCallback(GLFWCursorEnterCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWCursorEnterCallback create(GLFWCursorEnterCallbackI delegate) {
        return new GLFWCursorEnterCallback(delegate);
    }

    public GLFWCursorEnterCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, boolean entered) {
        if (delegate != null) {
            delegate.invoke(window, entered);
        }
    }

    public void free() { }

    public void close() { }
}
