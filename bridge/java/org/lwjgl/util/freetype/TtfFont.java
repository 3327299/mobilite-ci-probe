package org.lwjgl.util.freetype;

import java.util.TreeMap;
import java.util.Map;

/**
 * Minimal TrueType engine: glyf / loca / cmap / hmtx, no native code, so it
 * can be exercised on a desktop JVM before it ever reaches a device.
 *
 * Deliberately unsupported: CFF outlines, hinting, kerning, bitmap strikes.
 * A font without a glyf table still parses and still reports advances, but all
 * glyphs come out empty (text vanishes instead of crashing the game).
 */
public class TtfFont {

    public static final class Rendered {
        public int width;
        public int rows;
        public int pitch;
        public int left;
        public int top;
        public byte[] gray;
        public long advanceFixed;
        /** direct copy handed to MC; freed when the slot is reloaded */
        public java.nio.ByteBuffer buffer;
    }

    private final byte[] data;
    private final int unitsPerEm;
    private final int numGlyphs;
    private final int indexToLocFormat;
    private final int glyfOffset;
    private final int locaOffset;
    private final int hmtxOffset;
    private final int numberOfHMetrics;
    private final boolean hasOutlines;
    private final Map<Integer, Integer> charToGlyph = new TreeMap<Integer, Integer>();

    private int pixelSize = 16;

    public TtfFont(byte[] data) {
        this.data = data;
        int head = findTable("head");
        int maxp = findTable("maxp");
        int loca = findTable("loca");
        int glyf = findTable("glyf");
        int hhea = findTable("hhea");
        int hmtx = findTable("hmtx");
        if (head < 0 || maxp < 0 || hhea < 0) {
            throw new IllegalArgumentException("missing head/maxp/hhea: not a TrueType font");
        }
        this.unitsPerEm = u16(head + 18);
        this.indexToLocFormat = s16(head + 50);
        this.numGlyphs = u16(maxp + 4);
        this.locaOffset = loca;
        this.glyfOffset = glyf;
        this.hmtxOffset = hmtx;
        this.numberOfHMetrics = u16(hhea + 34);
        this.hasOutlines = loca >= 0 && glyf >= 0;
        readCmap(findTable("cmap"));
    }

    public boolean hasOutlines() {
        return hasOutlines;
    }

    public int glyphCount() {
        return numGlyphs;
    }

    public void setPixelSize(int size) {
        if (size > 0) {
            pixelSize = size;
        }
    }

    public int pixelSize() {
        return pixelSize;
    }

    // ---------------- cmap ----------------

    private void readCmap(int cmap) {
        if (cmap < 0) {
            return;
        }
        int count = u16(cmap + 2);
        int best = -1;
        int bestScore = -1;
        for (int i = 0; i < count; i++) {
            int rec = cmap + 4 + i * 8;
            int platform = u16(rec);
            int encoding = u16(rec + 2);
            int at = cmap + (int) u32(rec + 4);
            int format = u16(at);
            int score = format == 12 ? 6 : format == 4 ? 4 : format == 6 ? 2 : 0;
            if (platform == 3 && encoding == 10 && format == 12) {
                score += 3;
            }
            if (platform == 3 && encoding == 1 && format == 4) {
                score += 2;
            }
            if (platform == 0) {
                score += 1;
            }
            if (score > bestScore) {
                bestScore = score;
                best = at;
            }
        }
        if (best < 0) {
            return;
        }
        int format = u16(best);
        if (format == 4) {
            readFormat4(best);
        } else if (format == 12) {
            readFormat12(best);
        } else if (format == 6) {
            readFormat6(best);
        }
    }

    private void readFormat4(int t) {
        int segCount = u16(t + 6) / 2;
        int endBase = t + 14;
        int startBase = endBase + segCount * 2 + 2;
        int deltaBase = startBase + segCount * 2;
        int rangeBase = deltaBase + segCount * 2;
        for (int i = 0; i < segCount; i++) {
            int end = u16(endBase + i * 2);
            int start = u16(startBase + i * 2);
            int delta = s16(deltaBase + i * 2);
            int rangeOffset = u16(rangeBase + i * 2);
            if (start == 0xFFFF) {
                continue;
            }
            for (int c = start; c <= end && c <= 0xFFFF; c++) {
                int glyph;
                if (rangeOffset == 0) {
                    glyph = (c + delta) & 0xFFFF;
                } else {
                    int at = rangeBase + i * 2 + rangeOffset + (c - start) * 2;
                    if (at + 1 >= data.length) {
                        continue;
                    }
                    glyph = u16(at);
                    if (glyph == 0) {
                        continue;
                    }
                    glyph = (glyph + delta) & 0xFFFF;
                }
                if (glyph != 0) {
                    charToGlyph.put(Integer.valueOf(c), Integer.valueOf(glyph));
                }
            }
        }
    }

    private void readFormat12(int t) {
        long groups = u32(t + 12);
        for (int i = 0; i < groups; i++) {
            int at = t + 16 + i * 12;
            int start = (int) u32(at);
            int end = (int) u32(at + 4);
            int glyph = (int) u32(at + 8);
            for (int c = start; c <= end; c++) {
                charToGlyph.put(Integer.valueOf(c), Integer.valueOf(glyph + (c - start)));
            }
        }
    }

    private void readFormat6(int t) {
        int first = u16(t + 6);
        int count = u16(t + 8);
        for (int i = 0; i < count; i++) {
            int glyph = u16(t + 10 + i * 2);
            if (glyph != 0) {
                charToGlyph.put(Integer.valueOf(first + i), Integer.valueOf(glyph));
            }
        }
    }

    public int glyphIndex(int codePoint) {
        Integer g = charToGlyph.get(Integer.valueOf(codePoint));
        return g == null ? 0 : g.intValue();
    }

    public int[] codepoints() {
        int[] out = new int[charToGlyph.size()];
        int i = 0;
        for (Integer c : charToGlyph.keySet()) {
            out[i++] = c.intValue();
        }
        return out;
    }

    // ---------------- metrics ----------------

    public long advanceFixed(int glyph) {
        if (hmtxOffset < 0 || numberOfHMetrics == 0) {
            return 0L;
        }
        int index = glyph < numberOfHMetrics ? glyph : numberOfHMetrics - 1;
        double scale = (double) pixelSize / (double) unitsPerEm;
        return Math.round(u16(hmtxOffset + index * 4) * scale * 64.0);
    }

    // ---------------- outline ----------------

    private static final class Outline {
        double[] x;
        double[] y;
        boolean[] on;
        int[] end;
        double xMin = Double.MAX_VALUE;
        double yMin = Double.MAX_VALUE;
        double xMax = -Double.MAX_VALUE;
        double yMax = -Double.MAX_VALUE;
    }

    private int[] glyphRange(int glyph) {
        if (locaOffset < 0) {
            return null;
        }
        int g1;
        int g2;
        if (indexToLocFormat == 0) {
            g1 = u16(locaOffset + glyph * 2) * 2;
            g2 = u16(locaOffset + glyph * 2 + 2) * 2;
        } else {
            g1 = (int) u32(locaOffset + glyph * 4);
            g2 = (int) u32(locaOffset + glyph * 4 + 4);
        }
        if (g2 <= g1) {
            return null;
        }
        return new int[] { glyfOffset + g1, glyfOffset + g2 };
    }

    private Outline readGlyph(int glyph, int depth) {
        if (!hasOutlines || glyph < 0 || glyph >= numGlyphs) {
            return null;
        }
        int[] range = glyphRange(glyph);
        if (range == null) {
            return null;
        }
        int contours = s16(range[0]);
        if (contours == 0) {
            return null;
        }
        if (contours > 0) {
            return readSimple(range[0] + 10, contours);
        }
        return depth >= 4 ? null : readComposite(range[0] + 10, depth);
    }

    private Outline readSimple(int at, int contours) {
        int[] endPts = new int[contours];
        int points = 0;
        for (int i = 0; i < contours; i++) {
            endPts[i] = u16(at + i * 2);
            points = Math.max(points, endPts[i] + 1);
        }
        at += contours * 2;
        int instructions = u16(at);
        at += 2 + instructions;

        int[] flags = new int[points];
        for (int i = 0; i < points; ) {
            int flag = data[at++] & 0xFF;
            int repeat = (flag & 0x08) != 0 ? data[at++] & 0xFF : 0;
            for (int k = 0; k <= repeat && i < points; k++, i++) {
                flags[i] = flag;
            }
        }

        int[] xs = new int[points];
        int value = 0;
        for (int i = 0; i < points; i++) {
            if ((flags[i] & 0x02) != 0) {
                int delta = data[at++] & 0xFF;
                value += (flags[i] & 0x10) != 0 ? delta : -delta;
            } else if ((flags[i] & 0x10) == 0) {
                value += s16(at);
                at += 2;
            }
            xs[i] = value;
        }

        int[] ys = new int[points];
        value = 0;
        for (int i = 0; i < points; i++) {
            if ((flags[i] & 0x04) != 0) {
                int delta = data[at++] & 0xFF;
                value += (flags[i] & 0x20) != 0 ? delta : -delta;
            } else if ((flags[i] & 0x20) == 0) {
                value += s16(at);
                at += 2;
            }
            ys[i] = value;
        }

        Outline o = new Outline();
        o.x = toDoubleArray(xs);
        o.y = toDoubleArray(ys);
        o.on = new boolean[points];
        for (int i = 0; i < points; i++) {
            o.on[i] = (flags[i] & 0x01) != 0;
        }
        o.end = endPts;
        computeBounds(o);
        return o;
    }

    private Outline readComposite(int at, int depth) {
        double[] xs = new double[0];
        double[] ys = new double[0];
        boolean[] on = new boolean[0];
        int[] end = new int[0];
        int totalPoints = 0;
        int totalContours = 0;

        while (true) {
            int flags = u16(at);
            int componentGlyph = u16(at + 2);
            at += 4;
            int arg1;
            int arg2;
            if ((flags & 0x0001) != 0) {
                arg1 = s16(at);
                arg2 = s16(at + 2);
                at += 4;
            } else {
                arg1 = (data[at] & 0xFF);
                arg2 = (data[at + 1] & 0xFF);
                at += 2;
            }
            double dx = 0;
            double dy = 0;
            if ((flags & 0x0002) != 0) {
                dx = arg1;
                dy = arg2;
            }
            double a = 1;
            double b = 0;
            double c = 0;
            double d = 1;
            if ((flags & 0x0008) != 0) {
                double scale = s16(at) / 16384.0;
                at += 2;
                a = scale;
                d = scale;
            } else if ((flags & 0x0040) != 0) {
                a = s16(at) / 16384.0;
                d = s16(at + 2) / 16384.0;
                at += 4;
            } else if ((flags & 0x0080) != 0) {
                a = s16(at) / 16384.0;
                b = s16(at + 2) / 16384.0;
                c = s16(at + 4) / 16384.0;
                d = s16(at + 6) / 16384.0;
                at += 8;
            }
            Outline part = readGlyph(componentGlyph, depth + 1);
            if (part != null) {
                int n = part.x.length;
                xs = concat(xs, part.x);
                ys = concat(ys, part.y);
                on = concat(on, part.on);
                end = concat(end, part.end);
                for (int i = totalPoints; i < totalPoints + n; i++) {
                    double px = part.x[i - totalPoints];
                    double py = part.y[i - totalPoints];
                    xs[i] = px * a + py * c + dx;
                    ys[i] = px * b + py * d + dy;
                }
                totalPoints += n;
                totalContours += part.end.length;
            }
            if ((flags & 0x0020) == 0) {
                break;
            }
        }
        if (totalPoints == 0) {
            return null;
        }
        Outline o = new Outline();
        o.x = xs;
        o.y = ys;
        o.on = on;
        o.end = end;
        computeBounds(o);
        return o;
    }

    private static double[] concat(double[] a, double[] b) {
        double[] r = new double[a.length + b.length];
        System.arraycopy(a, 0, r, 0, a.length);
        System.arraycopy(b, 0, r, a.length, b.length);
        return r;
    }

    private static boolean[] concat(boolean[] a, boolean[] b) {
        boolean[] r = new boolean[a.length + b.length];
        System.arraycopy(a, 0, r, 0, a.length);
        System.arraycopy(b, 0, r, a.length, b.length);
        return r;
    }

    private static int[] concat(int[] a, int[] b) {
        int[] r = new int[a.length + b.length];
        System.arraycopy(a, 0, r, 0, a.length);
        System.arraycopy(b, 0, r, a.length, b.length);
        return r;
    }

    private static void computeBounds(Outline o) {
        for (int i = 0; i < o.x.length; i++) {
            o.xMin = Math.min(o.xMin, o.x[i]);
            o.xMax = Math.max(o.xMax, o.x[i]);
            o.yMin = Math.min(o.yMin, o.y[i]);
            o.yMax = Math.max(o.yMax, o.y[i]);
        }
    }

    private static double[] toDoubleArray(int[] v) {
        double[] r = new double[v.length];
        for (int i = 0; i < v.length; i++) {
            r[i] = v[i];
        }
        return r;
    }

    // ---------------- rasterize ----------------

    public Rendered render(int glyph) {
        Rendered out = new Rendered();
        out.pitch = 0;
        out.gray = new byte[0];
        out.advanceFixed = advanceFixed(glyph);
        Outline o = readGlyph(glyph, 0);
        if (o == null) {
            return out;
        }
        double scale = (double) pixelSize / (double) unitsPerEm;
        double[] px = new double[o.x.length];
        double[] py = new double[o.y.length];
        for (int i = 0; i < o.x.length; i++) {
            px[i] = o.x[i] * scale;
            py[i] = o.y[i] * scale;
        }
        double xMin = Double.MAX_VALUE;
        double xMax = -Double.MAX_VALUE;
        double yMin = Double.MAX_VALUE;
        double yMax = -Double.MAX_VALUE;
        for (int i = 0; i < px.length; i++) {
            xMin = Math.min(xMin, px[i]);
            xMax = Math.max(xMax, px[i]);
            yMin = Math.min(yMin, py[i]);
            yMax = Math.max(yMax, py[i]);
        }
        int left = (int) Math.floor(xMin);
        int top = (int) Math.ceil(yMax);
        int w = (int) Math.ceil(xMax) - left;
        int h = top - (int) Math.floor(yMin);
        if (w <= 0 || h <= 0) {
            return out;
        }
        int[] end = o.end;
        boolean[] on = o.on;

        double[][] seg = flatten(px, py, on, end);
        byte[] gray = new byte[w * h];
        double[] sx = seg[0];
        double[] sy = seg[1];
        int segCount = sx.length / 2;
        int ss = 4;
        for (int row = 0; row < h; row++) {
            for (int col = 0; col < w; col++) {
                int hits = 0;
                for (int j = 0; j < ss; j++) {
                    double py0 = top - (row + (j + 0.5) / ss);
                    for (int k = 0; k < ss; k++) {
                        double px0 = left + col + (k + 0.5) / ss;
                        if (inside(sx, sy, segCount, px0, py0)) {
                            hits++;
                        }
                    }
                }
                gray[row * w + col] = (byte) (hits * 255 / (ss * ss));
            }
        }
        out.width = w;
        out.rows = h;
        out.pitch = w;
        out.left = left;
        out.top = top;
        out.gray = gray;
        return out;
    }

    private static boolean inside(double[] sx, double[] sy, int segCount, double x, double y) {
        boolean in = false;
        for (int i = 0; i < segCount; i++) {
            double x0 = sx[i * 2];
            double y0 = sy[i * 2];
            double x1 = sx[i * 2 + 1];
            double y1 = sy[i * 2 + 1];
            if ((y0 > y) != (y1 > y)) {
                double xCross = x0 + (y - y0) * (x1 - x0) / (y1 - y0);
                if (xCross > x) {
                    in = !in;
                }
            }
        }
        return in;
    }

    /** TrueType contours -> line segments, quadratic curves flattened. */
    private static double[][] flatten(double[] px, double[] py, boolean[] on, int[] end) {
        int maxSeg = 4096;
        double[] sx = new double[maxSeg * 2];
        double[] sy = new double[maxSeg * 2];
        int n = 0;
        int start = 0;
        for (int c = 0; c < end.length; c++) {
            int stop = end[c] + 1;
            int count = stop - start;
            if (count < 2) {
                start = stop;
                continue;
            }
            // find an on-curve start point
            int startIdx = -1;
            for (int i = start; i < stop; i++) {
                if (on[i]) {
                    startIdx = i;
                    break;
                }
            }
            if (startIdx < 0) {
                startIdx = start;
            }
            double cx = px[startIdx];
            double cy = py[startIdx];
            int i = startIdx;
            int guard = 0;
            while (guard++ < count + 2) {
                int next = i + 1;
                if (next >= stop) {
                    next = start;
                }
                if (on[next]) {
                    n = addSeg(sx, sy, n, cx, cy, px[next], py[next]);
                    cx = px[next];
                    cy = py[next];
                    i = next;
                    if (next == startIdx) {
                        break;
                    }
                } else {
                    int after = next + 1;
                    if (after >= stop) {
                        after = start;
                    }
                    double ex = px[after];
                    double ey = py[after];
                    if (on[after]) {
                        n = addQuad(sx, sy, n, cx, cy, px[next], py[next], ex, ey);
                        cx = ex;
                        cy = ey;
                        i = after;
                        if (after == startIdx) {
                            break;
                        }
                    } else {
                        double mx = (px[next] + ex) * 0.5;
                        double my = (py[next] + ey) * 0.5;
                        n = addQuad(sx, sy, n, cx, cy, px[next], py[next], mx, my);
                        cx = mx;
                        cy = my;
                        i = next;
                    }
                }
                if (n >= maxSeg - 8) {
                    break;
                }
            }
            start = stop;
        }
        double[][] seg = new double[2][];
        double[] rx = new double[n * 2];
        double[] ry = new double[n * 2];
        System.arraycopy(sx, 0, rx, 0, n * 2);
        System.arraycopy(sy, 0, ry, 0, n * 2);
        seg[0] = rx;
        seg[1] = ry;
        return seg;
    }

    private static int addSeg(double[] sx, double[] sy, int n, double x0, double y0, double x1, double y1) {
        sx[n * 2] = x0;
        sy[n * 2] = y0;
        sx[n * 2 + 1] = x1;
        sy[n * 2 + 1] = y1;
        return n + 1;
    }

    private static int addQuad(double[] sx, double[] sy, int n, double x0, double y0,
            double cx, double cy, double x1, double y1) {
        double approx = Math.abs(cx - x0) + Math.abs(cy - y0) + Math.abs(x1 - cx) + Math.abs(y1 - cy);
        int steps = (int) Math.max(2, Math.min(16, Math.ceil(approx)));
        double lx = x0;
        double ly = y0;
        for (int i = 1; i <= steps; i++) {
            double t = (double) i / steps;
            double mt = 1 - t;
            double qx = mt * mt * x0 + 2 * mt * t * cx + t * t * x1;
            double qy = mt * mt * y0 + 2 * mt * t * cy + t * t * y1;
            n = addSeg(sx, sy, n, lx, ly, qx, qy);
            lx = qx;
            ly = qy;
        }
        return n;
    }

    // ---------------- bytes ----------------

    private int u16(int at) {
        return ((data[at] & 0xFF) << 8) | (data[at + 1] & 0xFF);
    }

    private int s16(int at) {
        return (short) (((data[at] & 0xFF) << 8) | (data[at + 1] & 0xFF));
    }

    private long u32(int at) {
        return ((long) (data[at] & 0xFF) << 24) | ((long) (data[at + 1] & 0xFF) << 16)
                | ((long) (data[at + 2] & 0xFF) << 8) | (long) (data[at + 3] & 0xFF);
    }

    private int findTable(String tag) {
        int numTables = u16(4);
        for (int i = 0; i < numTables; i++) {
            int rec = 12 + i * 16;
            char c0 = (char) (data[rec] & 0xFF);
            char c1 = (char) (data[rec + 1] & 0xFF);
            char c2 = (char) (data[rec + 2] & 0xFF);
            char c3 = (char) (data[rec + 3] & 0xFF);
            String name = new String(new char[] { c0, c1, c2, c3 });
            if (name.equals(tag)) {
                return (int) u32(rec + 8);
            }
        }
        return -1;
    }
}
