package org.lwjgl.util.freetype;

public class FT_Face {

    private final long id;

    private FT_Face(long id) {
        this.id = id;
    }

    public static FT_Face create(long id) {
        return new FT_Face(id);
    }

    public long id() {
        return id;
    }

    public FT_GlyphSlot glyph() {
        return new FT_GlyphSlot(this);
    }
}
