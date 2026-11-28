package org.lwjgl.util.freetype;

import org.lwjgl.system.MemoryStack;

public class FT_Vector {

    private long x;
    private long y;

    public static FT_Vector malloc(MemoryStack stack) {
        return new FT_Vector();
    }

    public FT_Vector set(long x, long y) {
        this.x = x;
        this.y = y;
        return this;
    }

    public long x() {
        return x;
    }

    public long y() {
        return y;
    }
}
