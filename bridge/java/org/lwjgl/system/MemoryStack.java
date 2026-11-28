package org.lwjgl.system;

import java.nio.ByteBuffer;
import java.nio.IntBuffer;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;

import org.lwjgl.PointerBuffer;

/**
 * Frame based scratch allocator. Every frame frees what it took when closed,
 * so MC's "try (MemoryStack stack = stackPush())" pattern keeps working.
 */
public final class MemoryStack {

    private static final ThreadLocal<MemoryStack> TLS = new ThreadLocal<MemoryStack>() {
        protected MemoryStack initialValue() {
            return new MemoryStack();
        }
    };

    private final ArrayDeque<List<Long>> frames = new ArrayDeque<List<Long>>();
    private long lastPointer;

    private MemoryStack() {
        frames.push(new ArrayList<Long>());
    }

    public static MemoryStack stackGet() {
        return TLS.get();
    }

    public static MemoryStack stackPush() {
        MemoryStack s = TLS.get();
        s.frames.push(new ArrayList<Long>());
        s.lastPointer = 0L;
        return s;
    }

    public int getPointer() {
        return (int) lastPointer;
    }

    public ByteBuffer malloc(int size) {
        long p = MemoryUtil.nmemAlloc(size);
        if (p != 0L) {
            List<Long> frame = frames.peek();
            if (frame != null) {
                frame.add(Long.valueOf(p));
            }
            lastPointer = p;
        }
        return p == 0L ? null : MemoryUtil.memByteBuffer(p, size);
    }

    public IntBuffer mallocInt(int count) {
        ByteBuffer b = malloc(count * 4);
        return b == null ? null : b.asIntBuffer();
    }

    public PointerBuffer mallocPointer(int count) {
        return PointerBuffer.allocate(count);
    }

    public IntBuffer callocInt(int count) {
        ByteBuffer b = malloc(count * 4);
        if (b != null) {
            for (int i = 0; i < count * 4; i++) {
                b.put(i, (byte) 0);
            }
        }
        return b == null ? null : b.asIntBuffer();
    }

    /** Pops one frame and frees everything allocated inside it. */
    public void close() {
        List<Long> frame = frames.poll();
        if (frame != null) {
            for (Long p : frame) {
                MemoryUtil.nmemFree(p.longValue());
            }
        }
        if (frames.isEmpty()) {
            frames.push(new ArrayList<Long>());
        }
        lastPointer = 0L;
    }
}
