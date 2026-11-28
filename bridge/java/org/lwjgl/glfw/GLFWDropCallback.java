package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWDropCallback implements GLFWDropCallbackI {

    private final GLFWDropCallbackI delegate;

    public GLFWDropCallback() {
        this.delegate = null;
    }

    public GLFWDropCallback(GLFWDropCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWDropCallback create(GLFWDropCallbackI delegate) {
        return new GLFWDropCallback(delegate);
    }

    public GLFWDropCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, int count, String names) {
        if (delegate != null) {
            delegate.invoke(window, count, names);
        }
    }

    public void free() { }

    public void close() { }

    public static String getName(long names, int index) { return ""; }
}
