package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWErrorCallback implements GLFWErrorCallbackI {

    private final GLFWErrorCallbackI delegate;

    public GLFWErrorCallback() {
        this.delegate = null;
    }

    public GLFWErrorCallback(GLFWErrorCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWErrorCallback create(GLFWErrorCallbackI delegate) {
        return new GLFWErrorCallback(delegate);
    }

    public GLFWErrorCallbackI delegate() {
        return delegate;
    }

    public void invoke(int error, int description) {
        if (delegate != null) {
            delegate.invoke(error, description);
        }
    }

    public void free() { }

    public void close() { }
}
