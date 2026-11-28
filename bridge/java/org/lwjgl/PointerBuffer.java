package org.lwjgl;

import java.nio.ByteBuffer;

import org.lwjgl.system.MemoryUtil;
import org.lwjgl.system.Pointer;

/** Pointer array backed by a native block, so address0() is a real address. */
public class PointerBuffer implements Pointer {

    private final int capacity;
    private long nativeAddress;
    private int position;

    private PointerBuffer(int capacity) {
        this.capacity = capacity;
        if (capacity > 0) {
            nativeAddress = MemoryUtil.nmemAlloc(capacity * 8);
        }
    }

    public static PointerBuffer allocate(int capacity) {
        return new PointerBuffer(capacity);
    }

    public int capacity() {
        return capacity;
    }

    public int limit() {
        return capacity;
    }

    public PointerBuffer position(int newPosition) {
        position = newPosition;
        return this;
    }

    public int position() {
        return position;
    }

    public int remaining() {
        return capacity - position;
    }

    public long address0() {
        return nativeAddress;
    }

    public long address() {
        return nativeAddress;
    }

    public long get() {
        return get(position++);
    }

    public long get(int index) {
        if (nativeAddress == 0L) {
            return 0L;
        }
        return org.robovm.rt.VM.getLong(nativeAddress + index * 8L);
    }

    public PointerBuffer put(long value) {
        org.robovm.rt.VM.setLong(nativeAddress + position * 8L, value);
        position++;
        return this;
    }

    public PointerBuffer put(int index, long value) {
        org.robovm.rt.VM.setLong(nativeAddress + index * 8L, value);
        return this;
    }

    public PointerBuffer put(ByteBuffer buffer) {
        return put(MemoryUtil.memAddress(buffer));
    }

    /** Only used by the shim layer; MC never frees a PointerBuffer itself. */
    public void freeNative() {
        if (nativeAddress != 0L) {
            MemoryUtil.nmemFree(nativeAddress);
            nativeAddress = 0L;
        }
    }
}
