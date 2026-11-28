package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWKeyCallback implements GLFWKeyCallbackI {

    private final GLFWKeyCallbackI delegate;

    public GLFWKeyCallback() {
        this.delegate = null;
    }

    public GLFWKeyCallback(GLFWKeyCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWKeyCallback create(GLFWKeyCallbackI delegate) {
        return new GLFWKeyCallback(delegate);
    }

    public GLFWKeyCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, int key, int scancode, int action, int mods) {
        if (delegate != null) {
            delegate.invoke(window, key, scancode, action, mods);
        }
    }

    public void free() { }

    public void close() { }
}
