package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWCharCallback implements GLFWCharCallbackI {

    private final GLFWCharCallbackI delegate;

    public GLFWCharCallback() {
        this.delegate = null;
    }

    public GLFWCharCallback(GLFWCharCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWCharCallback create(GLFWCharCallbackI delegate) {
        return new GLFWCharCallback(delegate);
    }

    public GLFWCharCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, int codepoint) {
        if (delegate != null) {
            delegate.invoke(window, codepoint);
        }
    }

    public void free() { }

    public void close() { }
}
