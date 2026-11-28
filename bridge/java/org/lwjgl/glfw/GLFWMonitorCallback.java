package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWMonitorCallback implements GLFWMonitorCallbackI {

    private final GLFWMonitorCallbackI delegate;

    public GLFWMonitorCallback() {
        this.delegate = null;
    }

    public GLFWMonitorCallback(GLFWMonitorCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWMonitorCallback create(GLFWMonitorCallbackI delegate) {
        return new GLFWMonitorCallback(delegate);
    }

    public GLFWMonitorCallbackI delegate() {
        return delegate;
    }

    public void invoke(long monitor, int event) {
        if (delegate != null) {
            delegate.invoke(monitor, event);
        }
    }

    public void free() { }

    public void close() { }
}
