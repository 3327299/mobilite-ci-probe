package org.lwjgl.opengl;

public interface GLDebugMessageCallbackI {
    void invoke(int source, int type, int id, int severity, int length, long message, long userParam);
}
