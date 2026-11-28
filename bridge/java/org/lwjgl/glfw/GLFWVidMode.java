package org.lwjgl.glfw;

import org.lwjgl.system.CustomBuffer;

/** One display mode. Values come from the UIKit screen, not from GLFW. */
public class GLFWVidMode {

    private final int width;
    private final int height;
    private final int redBits;
    private final int greenBits;
    private final int blueBits;
    private final int refreshRate;

    public GLFWVidMode(int width, int height, int redBits, int greenBits, int blueBits, int refreshRate) {
        this.width = width;
        this.height = height;
        this.redBits = redBits;
        this.greenBits = greenBits;
        this.blueBits = blueBits;
        this.refreshRate = refreshRate;
    }

    public int width() { return width; }

    public int height() { return height; }

    public int redBits() { return redBits; }

    public int greenBits() { return greenBits; }

    public int blueBits() { return blueBits; }

    public int refreshRate() { return refreshRate; }

    /** Array-like view: MC only ever asks for one mode. */
    public static class Buffer extends CustomBuffer {

        private final GLFWVidMode[] modes;
        private int cursor;

        public Buffer(GLFWVidMode[] modes) {
            this.modes = modes;
        }

        public int limit() { return modes.length; }

        public int remaining() { return modes.length - cursor; }

        public GLFWVidMode get() { return modes[cursor++]; }

        public GLFWVidMode get(int index) { return modes[index]; }

        public int width() { return modes[cursor].width(); }

        public int height() { return modes[cursor].height(); }

        public int redBits() { return modes[cursor].redBits(); }

        public int greenBits() { return modes[cursor].greenBits(); }

        public int blueBits() { return modes[cursor].blueBits(); }

        public int refreshRate() { return modes[cursor].refreshRate(); }

        public CustomBuffer position(int index) {
            cursor = index;
            return this;
        }

        public void free() { }
    }
}
