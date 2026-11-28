package org.lwjgl.openal;

import java.nio.IntBuffer;

/**
 * Silent OpenAL stand-in. iOS has no OpenAL, and refusing the device makes MC
 * abort audio init; instead the device "opens" and every call is a no-op, so
 * the game boots mutely instead of not at all.
 */
public final class ALC10 {

    public static final long DEVICE = 1L;
    public static final long CONTEXT = 2L;

    public static long alcOpenDevice(CharSequence deviceName) {
        return DEVICE;
    }

    public static boolean alcCloseDevice(long device) {
        return true;
    }

    public static long alcCreateContext(long device, IntBuffer attrList) {
        return CONTEXT;
    }

    public static boolean alcMakeContextCurrent(long context) {
        return true;
    }

    public static void alcDestroyContext(long context) { }

    public static int alcGetError(long device) {
        return 0;
    }

    public static int alcGetInteger(long device, int pname) {
        return 0;
    }

    public static void alcGetIntegerv(long device, int pname, IntBuffer values) {
        if (values != null) {
            for (int i = 0; i < values.remaining(); i++) {
                values.put(i, 0);
            }
        }
    }

    public static String alcGetString(long device, int pname) {
        return "";
    }

    public static boolean alcIsExtensionPresent(long device, CharSequence extname) {
        return false;
    }

    private ALC10() { }
}
