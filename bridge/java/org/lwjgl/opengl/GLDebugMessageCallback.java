package org.lwjgl.opengl;

public class GLDebugMessageCallback implements GLDebugMessageCallbackI {

    public static GLDebugMessageCallback create(GLDebugMessageCallbackI delegate) {
        return new GLDebugMessageCallback();
    }

    public void invoke(int source, int type, int id, int severity, int length, long message,
            long userParam) { }

    /** Message text is never produced without a debug driver. */
    public static String getMessage(int length, long message) {
        return "";
    }
}
