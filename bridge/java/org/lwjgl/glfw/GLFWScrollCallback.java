package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWScrollCallback implements GLFWScrollCallbackI {

    private final GLFWScrollCallbackI delegate;

    public GLFWScrollCallback() {
        this.delegate = null;
    }

    public GLFWScrollCallback(GLFWScrollCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWScrollCallback create(GLFWScrollCallbackI delegate) {
        return new GLFWScrollCallback(delegate);
    }

    public GLFWScrollCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, double xoffset, double yoffset) {
        if (delegate != null) {
            delegate.invoke(window, xoffset, yoffset);
        }
    }

    public void free() { }

    public void close() { }
}
