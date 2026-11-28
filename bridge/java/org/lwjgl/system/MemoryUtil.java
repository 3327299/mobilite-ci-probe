package org.lwjgl.system;

import java.nio.Buffer;
import java.nio.ByteBuffer;
import java.nio.FloatBuffer;
import java.nio.IntBuffer;
import java.util.HashMap;

import org.robovm.rt.VM;

/**
 * MemoryUtil over real native memory supplied by the MobiVM runtime.
 *
 * RoboVM gives us exactly what LWJGL needs from libc:
 *   VM.malloc / VM.free / VM.memset / VM.memcpy / VM.getXxx / VM.setXxx
 *   VM.newDirectByteBuffer(address, capacity)  -> wrap a native block as a Java buffer
 * so nothing here is a fake "address table". Addresses handed to the GL bridge
 * are real pointers and can be passed straight to OpenGL ES.
 */
public final class MemoryUtil {

    public interface MemoryAllocator {
        long malloc(long size);
        long realloc(long ptr, long size);
        void free(long ptr);
    }

    /** Size tracking exists only because VM has no realloc. */
    private static final HashMap<Long, Integer> SIZES = new HashMap<Long, Integer>();

    private static final MemoryAllocator ALLOCATOR = new MemoryAllocator() {
        public long malloc(long size) {
            return nmemAlloc(size);
        }

        public long realloc(long ptr, long size) {
            int old = sizeOf(ptr);
            long fresh = nmemAlloc(size);
            if (fresh != 0L && ptr != 0L && old > 0) {
                VM.memcpy(fresh, ptr, Math.min((long) old, size));
                nmemFree(ptr);
            }
            return fresh;
        }

        public void free(long ptr) {
            nmemFree(ptr);
        }
    };

    public static MemoryAllocator getAllocator(boolean debug) {
        return ALLOCATOR;
    }

    // ---------------- raw allocations ----------------

    public static long nmemAlloc(long size) {
        if (size <= 0L) {
            return 0L;
        }
        int bytes = (int) Math.min(size, Integer.MAX_VALUE);
        long p = VM.malloc(bytes);
        if (p != 0L) {
            SIZES.put(Long.valueOf(p), Integer.valueOf(bytes));
        }
        return p;
    }

    public static long nmemCalloc(long count, long size) {
        long total = count * size;
        long p = nmemAlloc(total);
        if (p != 0L) {
            VM.memset(p, (byte) 0, total);
        }
        return p;
    }

    public static void nmemFree(long ptr) {
        if (ptr == 0L) {
            return;
        }
        SIZES.remove(Long.valueOf(ptr));
        VM.free(ptr);
    }

    private static int sizeOf(long ptr) {
        Integer n = SIZES.get(Long.valueOf(ptr));
        return n == null ? 0 : n.intValue();
    }

    // ---------------- buffer <-> address ----------------

    public static long memAddress(ByteBuffer buffer) {
        return base(buffer) + buffer.position();
    }

    public static long memAddress0(ByteBuffer buffer) {
        return base(buffer);
    }

    /** Works for every direct buffer: RoboVM implements sun.nio.ch.DirectBuffer. */
    static long base(Buffer buffer) {
        return ((sun.nio.ch.DirectBuffer) buffer).address();
    }

    public static ByteBuffer memByteBuffer(long address, int capacity) {
        if (address == 0L) {
            return null;
        }
        return VM.newDirectByteBuffer(address, capacity);
    }

    public static IntBuffer memIntBuffer(long address, int capacity) {
        ByteBuffer b = memByteBuffer(address, capacity * 4);
        return b == null ? null : b.asIntBuffer();
    }

    public static FloatBuffer memFloatBuffer(long address, int capacity) {
        ByteBuffer b = memByteBuffer(address, capacity * 4);
        return b == null ? null : b.asFloatBuffer();
    }

    // ---------------- typed allocations ----------------

    public static ByteBuffer memAlloc(int size) {
        long p = nmemAlloc(size);
        return p == 0L ? null : VM.newDirectByteBuffer(p, size);
    }

    public static IntBuffer memAllocInt(int capacity) {
        ByteBuffer b = memAlloc(capacity * 4);
        return b == null ? null : b.asIntBuffer();
    }

    public static FloatBuffer memAllocFloat(int capacity) {
        ByteBuffer b = memAlloc(capacity * 4);
        return b == null ? null : b.asFloatBuffer();
    }

    public static ByteBuffer memRealloc(ByteBuffer buffer, int size) {
        long oldPtr = buffer == null ? 0L : base(buffer);
        int oldSize = sizeOf(oldPtr);
        long fresh = ALLOCATOR.realloc(oldPtr, size);
        if (fresh == 0L) {
            return null;
        }
        if (buffer != null && oldSize > 0) {
            VM.memcpy(fresh, oldPtr, Math.min(oldSize, size));
        }
        return VM.newDirectByteBuffer(fresh, size);
    }

    public static void memFree(java.nio.Buffer buffer) {
        if (buffer == null || buffer.capacity() == 0) {
            return;
        }
        nmemFree(base(buffer));
    }

    // ---------------- bulk ops ----------------

    public static void memCopy(long dst, long src, long bytes) {
        VM.memcpy(dst, src, bytes);
    }

    public static void memSet(long ptr, int value, long bytes) {
        VM.memset(ptr, (byte) value, bytes);
    }

    public static byte memGetByte(long ptr) {
        return VM.getByte(ptr);
    }

    public static int memGetInt(long ptr) {
        return VM.getInt(ptr);
    }

    public static void memPutByte(long ptr, byte value) {
        VM.setByte(ptr, value);
    }

    public static void memPutShort(long ptr, short value) {
        VM.setShort(ptr, value);
    }

    public static void memPutInt(long ptr, int value) {
        VM.setInt(ptr, value);
    }

    public static void memPutFloat(long ptr, float value) {
        VM.setFloat(ptr, value);
    }

    public static String memUTF8(long ptr) {
        return ptr == 0L ? null : VM.newStringUTF(ptr);
    }

    private MemoryUtil() { }
}
