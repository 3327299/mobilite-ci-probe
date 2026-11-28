package org.lwjgl.glfw;

/** Callback handle. It owns no native memory; it only forwards to the delegate. */
public class GLFWCharModsCallback implements GLFWCharModsCallbackI {

    private final GLFWCharModsCallbackI delegate;

    public GLFWCharModsCallback() {
        this.delegate = null;
    }

    public GLFWCharModsCallback(GLFWCharModsCallbackI delegate) {
        this.delegate = delegate;
    }

    public static GLFWCharModsCallback create(GLFWCharModsCallbackI delegate) {
        return new GLFWCharModsCallback(delegate);
    }

    public GLFWCharModsCallbackI delegate() {
        return delegate;
    }

    public void invoke(long window, int codepoint, int mods) {
        if (delegate != null) {
            delegate.invoke(window, codepoint, mods);
        }
    }

    public void free() { }

    public void close() { }
}
