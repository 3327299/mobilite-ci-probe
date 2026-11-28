package org.lwjgl.opengl;

public interface GLDebugMessageARBCallbackI {
    void invoke(int source, int type, int id, int severity, int length, long message, long userParam);
}
