package org.lwjgl.opengl;

/** No ES 3.0 debug output; accepting the callback keeps MC's debug setup quiet. */
public final class KHRDebug {

    public static void glDebugMessageCallback(GLDebugMessageCallbackI callback, long userParam) { }

    public static void glDebugMessageControl(int source, int type, int severity, int[] ids,
            boolean enabled) { }

    private KHRDebug() { }
}
