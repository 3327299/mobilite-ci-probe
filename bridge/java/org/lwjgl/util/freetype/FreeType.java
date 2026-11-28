package org.lwjgl.util.freetype;

import java.nio.ByteBuffer;
import java.nio.IntBuffer;
import java.util.HashMap;
import java.util.Map;

import org.lwjgl.PointerBuffer;

/**
 * FreeType entry points MC uses, answered by {@link TtfFont} in pure Java.
 *
 * iOS has no libfreetype, and MC 1.21 builds its font atlas through this API,
 * so a stub here means "no text at all". The engine covers glyf outlines;
 * CFF fonts parse but produce empty glyphs (logged once).
 */
public final class FreeType {

    public static final int FT_ENCODING_UNICODE = 0x756E6963;

    private static final Map<Long, TtfFont> FACES = new HashMap<Long, TtfFont>();
    private static final Map<Long, byte[]> FACE_SLOT = new HashMap<Long, byte[]>();
    private static final Map<Long, TtfFont.Rendered> SLOTS = new HashMap<Long, TtfFont.Rendered>();
    private static long nextFace = 0x100L;
    private static boolean warnedCff;

    public static int FT_Init_FreeType(PointerBuffer library) {
        if (library != null && library.remaining() > 0) {
            library.put(0, 0x1L);
        }
        return 0;
    }

    public static int FT_Done_Library(long library) {
        return 0;
    }

    public static int FT_New_Memory_Face(long library, ByteBuffer data, long size,
            PointerBuffer aface) {
        try {
            byte[] bytes = new byte[(int) size];
            ByteBuffer dup = data.duplicate();
            dup.position(0);
            dup.get(bytes, 0, (int) size);
            TtfFont font = new TtfFont(bytes);
            if (!font.hasOutlines() && !warnedCff) {
                warnedCff = true;
                System.err.println("[FreeType] font has no glyf table (CFF?): glyphs will be empty");
            }
            long id = nextFace++;
            FACES.put(Long.valueOf(id), font);
            SLOTS.put(Long.valueOf(id), new TtfFont.Rendered());
            if (aface != null && aface.remaining() > 0) {
                aface.put(0, id);
            }
            return 0;
        } catch (Throwable t) {
            System.err.println("[FreeType] FT_New_Memory_Face failed: " + t);
            return 1;
        }
    }

    public static int FT_Done_Face(FT_Face face) {
        if (face != null) {
            FACES.remove(Long.valueOf(face.id()));
            SLOTS.remove(Long.valueOf(face.id()));
        }
        return 0;
    }

    public static int FT_Select_Charmap(FT_Face face, int encoding) {
        return 0;
    }

    public static int FT_Set_Pixel_Sizes(FT_Face face, int charWidth, int charHeight) {
        TtfFont font = font(face);
        if (font != null) {
            font.setPixelSize(charHeight > 0 ? charHeight : charWidth);
        }
        return 0;
    }

    public static int FT_Load_Glyph(FT_Face face, int glyphIndex, int loadFlags) {
        TtfFont font = font(face);
        if (font == null) {
            return 1;
        }
        TtfFont.Rendered previous = SLOTS.get(Long.valueOf(face.id()));
        if (previous != null && previous.buffer != null) {
            org.lwjgl.system.MemoryUtil.memFree(previous.buffer);
            previous.buffer = null;
        }
        TtfFont.Rendered rendered = font.render(glyphIndex);
        SLOTS.put(Long.valueOf(face.id()), rendered);
        return 0;
    }

    public static void FT_Set_Transform(FT_Face face, FT_Matrix matrix, FT_Vector delta) {
        // Glyphs are always drawn upright by MC's font pipeline; rotation is unused.
    }

    public static long FT_Get_First_Char(FT_Face face, IntBuffer agindex) {
        TtfFont font = font(face);
        if (font == null) {
            return 0L;
        }
        int[] cps = font.codepoints();
        if (cps.length == 0) {
            return 0L;
        }
        if (agindex != null && agindex.remaining() > 0) {
            agindex.put(0, font.glyphIndex(cps[0]));
        }
        return cps[0];
    }

    public static long FT_Get_Next_Char(FT_Face face, long charcode, IntBuffer agindex) {
        TtfFont font = font(face);
        if (font == null) {
            return 0L;
        }
        int[] cps = font.codepoints();
        for (int i = 0; i < cps.length; i++) {
            if (cps[i] > charcode) {
                if (agindex != null && agindex.remaining() > 0) {
                    agindex.put(0, font.glyphIndex(cps[i]));
                }
                return cps[i];
            }
        }
        return 0L;
    }

    public static String FT_Get_Font_Format(FT_Face face) {
        TtfFont font = font(face);
        return font != null && font.hasOutlines() ? "TrueType" : "CFF";
    }

    public static String FT_Error_String(int errorCode) {
        return errorCode == 0 ? "no error" : ("freetype error " + errorCode);
    }

    static TtfFont font(FT_Face face) {
        return face == null ? null : FACES.get(Long.valueOf(face.id()));
    }

    static TtfFont.Rendered slot(FT_Face face) {
        TtfFont.Rendered r = face == null ? null : SLOTS.get(Long.valueOf(face.id()));
        return r == null ? new TtfFont.Rendered() : r;
    }

    private FreeType() { }
}
