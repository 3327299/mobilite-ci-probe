package org.lwjgl.openal;

public final class ALC11 {

    public static int alcGetInteger(long device, int pname) {
        return ALC10.alcGetInteger(device, pname);
    }

    private ALC11() { }
}
