package org.lwjgl;

import java.nio.ByteBuffer;

public final class BufferUtils {

    public static ByteBuffer createByteBuffer(int size) {
        return ByteBuffer.allocateDirect(size);
    }

    private BufferUtils() { }
}
