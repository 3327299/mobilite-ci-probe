package org.lwjgl.opengl;

public class GLDebugMessageARBCallback implements GLDebugMessageARBCallbackI {

    public static GLDebugMessageARBCallback create(GLDebugMessageARBCallbackI delegate) {
        return new GLDebugMessageARBCallback();
    }

    public void invoke(int source, int type, int id, int severity, int length, long message,
            long userParam) { }
}
