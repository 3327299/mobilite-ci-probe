package org.lwjgl.openal;

public final class AL {

    public static ALCapabilities createCapabilities(ALCCapabilities alcCaps) {
        return new ALCapabilities();
    }

    private AL() { }
}
