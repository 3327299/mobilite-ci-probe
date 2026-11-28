package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWWindowSizeCallback implements GLFWWindowSizeCallbackI {

    private final GLFWWindowSizeCallbackI delegate;

    public GLFWWindowSizeCallback() {
        this.delegate = null;
    }

    public GLFWWindowSizeCallback(GLFWWindowSizeCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWWindowSizeCallback create(GLFWWindowSizeCallbackI delegate) {
        return new GLFWWindowSizeCallback(delegate);
    }

    public GLFWWindowSizeCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, int width, int height) {
        if (delegate != null) {
            delegate.invoke(window, width, height);
        }
    }

    public void free() { }

    public void close() { }
}
