package org.lwjgl.stb;

import java.nio.ByteBuffer;
import java.nio.IntBuffer;

/**
 * No stb_image implementation. MC uses it for window icons and screenshots,
 * neither of which is on the boot path; failures stay local to that feature.
 */
public final class STBImage {

    public static String stbi_failure_reason() {
        return "stb_image not available in the AOT bridge";
    }

    public static ByteBuffer stbi_load_from_memory(ByteBuffer buffer, IntBuffer x, IntBuffer y,
            IntBuffer channelsInFile, int desiredChannels) {
        return null;
    }

    public static void nstbi_image_free(long data) { }

    private STBImage() { }
}
