package org.lwjgl.system;

/** Only the members MC touches; it is used as a return type for buffer cursors. */
public abstract class CustomBuffer {

    public CustomBuffer position(int position) {
        return this;
    }
}
