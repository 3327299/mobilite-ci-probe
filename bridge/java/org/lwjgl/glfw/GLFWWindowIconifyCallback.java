package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWWindowIconifyCallback implements GLFWWindowIconifyCallbackI {

    private final GLFWWindowIconifyCallbackI delegate;

    public GLFWWindowIconifyCallback() {
        this.delegate = null;
    }

    public GLFWWindowIconifyCallback(GLFWWindowIconifyCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWWindowIconifyCallback create(GLFWWindowIconifyCallbackI delegate) {
        return new GLFWWindowIconifyCallback(delegate);
    }

    public GLFWWindowIconifyCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, boolean iconified) {
        if (delegate != null) {
            delegate.invoke(window, iconified);
        }
    }

    public void free() { }

    public void close() { }
}
