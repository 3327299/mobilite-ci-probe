package org.lwjgl.util.freetype;

import java.nio.ByteBuffer;

import org.lwjgl.system.MemoryUtil;

public class FT_Bitmap {

    private final FT_Face face;

    public FT_Bitmap(FT_Face face) {
        this.face = face;
    }

    public int width() {
        return FreeType.slot(face).width;
    }

    public int rows() {
        return FreeType.slot(face).rows;
    }

    /** FT_PIXEL_MODE_GRAY */
    public byte pixel_mode() {
        return 2;
    }

    /** Row-major gray coverage, pitch == width. */
    public ByteBuffer buffer(int index) {
        TtfFont.Rendered r = FreeType.slot(face);
        if (r.gray == null || r.gray.length == 0) {
            return null;
        }
        if (r.buffer == null || r.buffer.capacity() != r.gray.length) {
            if (r.buffer != null) {
                MemoryUtil.memFree(r.buffer);
            }
            r.buffer = MemoryUtil.memAlloc(r.gray.length);
        }
        for (int i = 0; i < r.gray.length; i++) {
            r.buffer.put(i, r.gray[i]);
        }
        return r.buffer;
    }
}
