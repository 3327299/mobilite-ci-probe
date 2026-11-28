package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWFramebufferSizeCallback implements GLFWFramebufferSizeCallbackI {

    private final GLFWFramebufferSizeCallbackI delegate;

    public GLFWFramebufferSizeCallback() {
        this.delegate = null;
    }

    public GLFWFramebufferSizeCallback(GLFWFramebufferSizeCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWFramebufferSizeCallback create(GLFWFramebufferSizeCallbackI delegate) {
        return new GLFWFramebufferSizeCallback(delegate);
    }

    public GLFWFramebufferSizeCallbackI delegate() {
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
