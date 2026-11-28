package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWWindowFocusCallback implements GLFWWindowFocusCallbackI {

    private final GLFWWindowFocusCallbackI delegate;

    public GLFWWindowFocusCallback() {
        this.delegate = null;
    }

    public GLFWWindowFocusCallback(GLFWWindowFocusCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWWindowFocusCallback create(GLFWWindowFocusCallbackI delegate) {
        return new GLFWWindowFocusCallback(delegate);
    }

    public GLFWWindowFocusCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, boolean focused) {
        if (delegate != null) {
            delegate.invoke(window, focused);
        }
    }

    public void free() { }

    public void close() { }
}
