package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWMouseButtonCallback implements GLFWMouseButtonCallbackI {

    private final GLFWMouseButtonCallbackI delegate;

    public GLFWMouseButtonCallback() {
        this.delegate = null;
    }

    public GLFWMouseButtonCallback(GLFWMouseButtonCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWMouseButtonCallback create(GLFWMouseButtonCallbackI delegate) {
        return new GLFWMouseButtonCallback(delegate);
    }

    public GLFWMouseButtonCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, int button, int action, int mods) {
        if (delegate != null) {
            delegate.invoke(window, button, action, mods);
        }
    }

    public void free() { }

    public void close() { }
}
