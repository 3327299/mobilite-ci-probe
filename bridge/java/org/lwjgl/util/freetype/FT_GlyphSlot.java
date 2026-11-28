package org.lwjgl.util.freetype;

public class FT_GlyphSlot {

    private final FT_Face face;

    public FT_GlyphSlot(FT_Face face) {
        this.face = face;
    }

    public FT_Bitmap bitmap() {
        return new FT_Bitmap(face);
    }

    public FT_Vector advance() {
        TtfFont.Rendered r = FreeType.slot(face);
        FT_Vector v = new FT_Vector();
        v.set(r.advanceFixed, 0L);
        return v;
    }

    public int bitmap_left() {
        return FreeType.slot(face).left;
    }

    public int bitmap_top() {
        return FreeType.slot(face).top;
    }
}
