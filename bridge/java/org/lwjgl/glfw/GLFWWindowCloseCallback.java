package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWWindowCloseCallback implements GLFWWindowCloseCallbackI {

    private final GLFWWindowCloseCallbackI delegate;

    public GLFWWindowCloseCallback() {
        this.delegate = null;
    }

    public GLFWWindowCloseCallback(GLFWWindowCloseCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWWindowCloseCallback create(GLFWWindowCloseCallbackI delegate) {
        return new GLFWWindowCloseCallback(delegate);
    }

    public GLFWWindowCloseCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window) {
        if (delegate != null) {
            delegate.invoke(window);
        }
    }

    public void free() { }

    public void close() { }
}
