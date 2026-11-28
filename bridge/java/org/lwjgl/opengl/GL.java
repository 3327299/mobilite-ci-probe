package org.lwjgl.opengl;

public final class GL {

    private static GLCapabilities CAPS;

    public static GLCapabilities createCapabilities() {
        if (CAPS == null) {
            CAPS = new GLCapabilities();
        }
        return CAPS;
    }

    public static GLCapabilities getCapabilities() {
        return CAPS == null ? createCapabilities() : CAPS;
    }

    private GL() { }
}
