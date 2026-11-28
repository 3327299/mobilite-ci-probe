package org.lwjgl.glfw;

import java.nio.ByteBuffer;

import org.lwjgl.system.CustomBuffer;
import org.lwjgl.system.MemoryStack;

public class GLFWImage {

    public int width;
    public int height;
    public ByteBuffer pixels;

    public static Buffer malloc(int count, MemoryStack stack) {
        return new Buffer(count, stack);
    }

    public static class Buffer extends CustomBuffer {

        private final GLFWImage[] images;
        private int cursor;

        Buffer(int count, MemoryStack stack) {
            images = new GLFWImage[count];
            for (int i = 0; i < count; i++) {
                images[i] = new GLFWImage();
            }
        }

        public int limit() { return images.length; }

        public Buffer width(int value) {
            images[cursor].width = value;
            return this;
        }

        public Buffer height(int value) {
            images[cursor].height = value;
            return this;
        }

        public Buffer pixels(ByteBuffer value) {
            images[cursor].pixels = value;
            return this;
        }

        public Buffer width(int index, int value) {
            images[index].width = value;
            return this;
        }

        public Buffer height(int index, int value) {
            images[index].height = value;
            return this;
        }

        public Buffer pixels(int index, ByteBuffer value) {
            images[index].pixels = value;
            return this;
        }

        public CustomBuffer position(int index) {
            cursor = index;
            return this;
        }

        public void free() { }
    }
}
