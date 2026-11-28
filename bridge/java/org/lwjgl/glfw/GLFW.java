package org.lwjgl.glfw;

import java.nio.ByteBuffer;

import org.lwjgl.PointerBuffer;
import org.robovm.objc.annotation.Method;
import org.robovm.objc.annotation.NativeClass;

/**
 * The GLFW surface MC talks to. The window itself is a UIKit view owned by
 * MobiGLFW (see bridge/glfw-ios/GLFWIos.m); this class only keeps the LWJGL
 * signatures and routes input.
 *
 * Signatures here must match MC's bytecode exactly - AOT resolves them statically,
 * so a wrong return type is a runtime NoSuchMethodError, not a compile error.
 */
@NativeClass("MobiGLFW")
public class GLFW {

    public static final int GLFW_TRUE = 1;
    public static final int GLFW_FALSE = 0;
    public static final int GLFW_PRESS = 1;
    public static final int GLFW_RELEASE = 0;
    public static final int GLFW_REPEAT = 2;

    public static final int GLFW_CONTEXT_VERSION_MAJOR = 0x00022002;
    public static final int GLFW_CONTEXT_VERSION_MINOR = 0x00022003;
    public static final int GLFW_OPENGL_PROFILE = 0x00022008;
    public static final int GLFW_OPENGL_CORE_PROFILE = 0x00032001;
    public static final int GLFW_VISIBLE = 0x00020004;
    public static final int GLFW_RESIZABLE = 0x00020007;
    public static final int GLFW_SCALE_TO_MONITOR = 0x0002100D;

    public static final int GLFW_CURSOR = 0x00033001;
    public static final int GLFW_CURSOR_NORMAL = 0x00034001;
    public static final int GLFW_CURSOR_DISABLED = 0x00034003;
    public static final int GLFW_STICKY_KEYS = 0x00033002;
    public static final int GLFW_STICKY_MOUSE_BUTTONS = 0x00033003;

    public static final int GLFW_MOUSE_BUTTON_LEFT = 0;
    public static final int GLFW_MOUSE_BUTTON_RIGHT = 1;
    public static final int GLFW_MOUSE_BUTTON_MIDDLE = 2;

    private static final long WINDOW = 1L;
    private static final long MONITOR = 2L;
    private static final long PRIMARY_MONITOR = 3L;

    private static int screenWidth = 1179;
    private static int screenHeight = 2556;
    private static int framebufferWidth = 1179;
    private static int framebufferHeight = 2556;
    private static double timeBase;

    // ---- native side (MobiGLFW / GLFWIos.m) ----

    @Method(selector = "startWithWidth:height:scale:")
    private static native boolean start(double w, double h, double scale);

    @Method(selector = "makeCurrent")
    private static native void makeCurrent();

    @Method(selector = "swap")
    private static native void swap();

    @Method(selector = "shouldClose")
    private static native boolean shouldClose();

    @Method(selector = "procAddress:")
    private static native long procAddress(String name);

    @Method(selector = "framebufferWidth")
    private static native double nativeFramebufferWidth();

    @Method(selector = "framebufferHeight")
    private static native double nativeFramebufferHeight();

    @Method(selector = "popEvent")
    private static native boolean popEvent();

    @Method(selector = "eventType")
    private static native int eventType();

    @Method(selector = "eventA")
    private static native int eventA();

    @Method(selector = "eventB")
    private static native int eventB();

    @Method(selector = "eventX")
    private static native double eventX();

    @Method(selector = "eventY")
    private static native double eventY();

    @Method(selector = "pushEventType:a:b:x:y:")
    public static native void pushEvent(int type, int a, int b, double x, double y);

    @Method(selector = "resetInput")
    public static native void MobiInputReset();

    // ---- window lifecycle ----

    public static boolean glfwInit() {
        timeBase = System.nanoTime();
        return true;
    }

    public static void glfwDefaultWindowHints() { }

    public static void glfwWindowHint(int hint, int value) { }

    public static long glfwCreateWindow(int width, int height, CharSequence title,
            long monitor, long share) {
        if (width > 0 && height > 0) {
            screenWidth = width;
            screenHeight = height;
            framebufferWidth = width;
            framebufferHeight = height;
        }
        double scale = 1.0;
        if (!start(width, height, scale)) {
            return 0L;
        }
        return WINDOW;
    }

    public static void glfwDestroyWindow(long window) { }

    public static void glfwTerminate() {
        MobiInputReset();
        Input.reset();
    }

    public static void glfwMakeContextCurrent(long window) {
        makeCurrent();
    }

    public static long glfwGetCurrentContext() {
        return WINDOW;
    }

    public static void glfwSwapBuffers(long window) {
        swap();
    }

    public static void glfwSwapInterval(int interval) { }

    public static void glfwPollEvents() {
        pollInput();
    }

    public static void glfwWaitEventsTimeout(double timeout) {
        pollInput();
        try {
            Thread.sleep((long) (timeout * 1000.0));
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    public static boolean glfwWindowShouldClose(long window) {
        return shouldClose();
    }

    public static void glfwSetWindowShouldClose(long window, boolean value) { }

    public static void glfwSetWindowTitle(long window, CharSequence title) { }

    public static void glfwSetWindowIcon(long window, GLFWImage.Buffer images) { }

    public static void glfwSetWindowSizeLimits(long window, int minWidth, int minHeight,
            int maxWidth, int maxHeight) { }

    public static void glfwSetWindowPos(long window, int x, int y) { }

    public static void glfwGetWindowPos(long window, int[] xpos, int[] ypos) {
        if (xpos != null && xpos.length > 0) xpos[0] = 0;
        if (ypos != null && ypos.length > 0) ypos[0] = 0;
    }

    public static void glfwGetFramebufferSize(long window, int[] width, int[] height) {
        double w = nativeFramebufferWidth();
        double h = nativeFramebufferHeight();
        framebufferWidth = w > 0 ? (int) w : framebufferWidth;
        framebufferHeight = h > 0 ? (int) h : framebufferHeight;
        if (width != null && width.length > 0) width[0] = framebufferWidth;
        if (height != null && height.length > 0) height[0] = framebufferHeight;
    }

    public static long glfwGetWindowMonitor(long window) {
        return 0L;
    }

    public static void glfwSetWindowMonitor(long window, long monitor, int x, int y,
            int width, int height, int refreshRate) { }

    public static void glfwFocusWindow(long window) { }

    public static void glfwRequestWindowAttention(long window) { }

    public static void glfwSetWindowAttrib(long window, int attrib, int value) { }

    public static boolean glfwGetWindowAttrib(long window, int attrib) {
        return true;
    }

    // ---- monitors / time ----

    public static int glfwGetPlatform() {
        return 0;
    }

    public static long glfwGetPrimaryMonitor() {
        return PRIMARY_MONITOR;
    }

    public static PointerBuffer glfwGetMonitors() {
        PointerBuffer monitors = PointerBuffer.allocate(1);
        monitors.put(PRIMARY_MONITOR);
        monitors.position(0);
        return monitors;
    }

    public static void glfwGetMonitorPos(long monitor, int[] xpos, int[] ypos) {
        if (xpos != null && xpos.length > 0) xpos[0] = 0;
        if (ypos != null && ypos.length > 0) ypos[0] = 0;
    }

    public static GLFWVidMode glfwGetVideoMode(long monitor) {
        return new GLFWVidMode(framebufferWidth, framebufferHeight, 8, 8, 8, 60);
    }

    public static GLFWVidMode.Buffer glfwGetVideoModes(long monitor) {
        return new GLFWVidMode.Buffer(new GLFWVidMode[] { glfwGetVideoMode(monitor) });
    }

    public static double glfwGetTime() {
        return (System.nanoTime() - timeBase) / 1.0e9;
    }

    public static int glfwGetError(PointerBuffer description) {
        return 0;
    }

    public static String glfwGetClipboardString(long window) {
        return "";
    }

    public static void glfwSetClipboardString(long window, ByteBuffer text) { }

    // ---- input queries ----

    public static final int EVENT_KEY = 0, EVENT_MOUSE = 1, EVENT_CURSOR = 2, EVENT_SCROLL = 3;

    public static final class Input {
        static final java.util.BitSet keys = new java.util.BitSet();
        static final java.util.BitSet buttons = new java.util.BitSet();
        static double cursorX, cursorY;
        static boolean grabbed = true;

        static void reset() {
            keys.clear();
            buttons.clear();
            cursorX = cursorY = 0;
        }
    }

    public static int glfwGetKey(long window, int key) {
        return Input.keys.get(key) ? GLFW_PRESS : GLFW_RELEASE;
    }

    public static String glfwGetKeyName(int key, int scancode) {
        if (key == 32) return " ";
        if (key >= 32 && key < 127) return String.valueOf((char) key);
        return null;
    }

    public static int glfwGetMouseButton(long window, int button) {
        return Input.buttons.get(button) ? GLFW_PRESS : GLFW_RELEASE;
    }

    public static void glfwGetCursorPos(long window, double[] xpos, double[] ypos) {
        if (xpos != null && xpos.length > 0) xpos[0] = Input.cursorX;
        if (ypos != null && ypos.length > 0) ypos[0] = Input.cursorY;
    }

    public static void glfwSetCursorPos(long window, double x, double y) {
        Input.cursorX = x;
        Input.cursorY = y;
        pushEvent(EVENT_CURSOR, 0, 0, x, y);
    }

    public static void glfwSetInputMode(long window, int mode, int value) {
        if (mode == GLFW_CURSOR) {
            Input.grabbed = value == GLFW_CURSOR_DISABLED;
        }
    }

    public static int glfwGetInputMode(long window, int mode) {
        if (mode == GLFW_CURSOR) {
            return Input.grabbed ? GLFW_CURSOR_DISABLED : GLFW_CURSOR_NORMAL;
        }
        return 0;
    }

    public static boolean glfwRawMouseMotionSupported() {
        return true;
    }

    // ---- callbacks ----

    private static GLFWKeyCallbackI keyCb;
    private static GLFWCharCallbackI charCb;
    private static GLFWCharModsCallbackI charModsCb;
    private static GLFWCursorPosCallbackI cursorCb;
    private static GLFWCursorEnterCallbackI cursorEnterCb;
    private static GLFWMouseButtonCallbackI mouseCb;
    private static GLFWScrollCallbackI scrollCb;
    private static GLFWFramebufferSizeCallbackI fbSizeCb;
    private static GLFWWindowSizeCallbackI sizeCb;
    private static GLFWWindowPosCallbackI posCb;
    private static GLFWWindowFocusCallbackI focusCb;
    private static GLFWWindowIconifyCallbackI iconifyCb;
    private static GLFWWindowCloseCallbackI closeCb;
    private static GLFWMonitorCallbackI monitorCb;
    private static GLFWErrorCallbackI errorCb;
    private static GLFWDropCallbackI dropCb;

    public static GLFWKeyCallback glfwSetKeyCallback(long window, GLFWKeyCallbackI cb) {
        keyCb = cb;
        return new GLFWKeyCallback(cb);
    }

    public static GLFWCharCallback glfwSetCharCallback(long window, GLFWCharCallbackI cb) {
        charCb = cb;
        return new GLFWCharCallback(cb);
    }

    public static GLFWCharModsCallback glfwSetCharModsCallback(long window, GLFWCharModsCallbackI cb) {
        charModsCb = cb;
        return new GLFWCharModsCallback(cb);
    }

    public static GLFWCursorPosCallback glfwSetCursorPosCallback(long window, GLFWCursorPosCallbackI cb) {
        cursorCb = cb;
        return new GLFWCursorPosCallback(cb);
    }

    public static GLFWCursorEnterCallback glfwSetCursorEnterCallback(long window, GLFWCursorEnterCallbackI cb) {
        cursorEnterCb = cb;
        return new GLFWCursorEnterCallback(cb);
    }

    public static GLFWMouseButtonCallback glfwSetMouseButtonCallback(long window, GLFWMouseButtonCallbackI cb) {
        mouseCb = cb;
        return new GLFWMouseButtonCallback(cb);
    }

    public static GLFWScrollCallback glfwSetScrollCallback(long window, GLFWScrollCallbackI cb) {
        scrollCb = cb;
        return new GLFWScrollCallback(cb);
    }

    public static GLFWFramebufferSizeCallback glfwSetFramebufferSizeCallback(long window,
            GLFWFramebufferSizeCallbackI cb) {
        fbSizeCb = cb;
        return new GLFWFramebufferSizeCallback(cb);
    }

    public static GLFWWindowSizeCallback glfwSetWindowSizeCallback(long window, GLFWWindowSizeCallbackI cb) {
        sizeCb = cb;
        return new GLFWWindowSizeCallback(cb);
    }

    public static GLFWWindowPosCallback glfwSetWindowPosCallback(long window, GLFWWindowPosCallbackI cb) {
        posCb = cb;
        return new GLFWWindowPosCallback(cb);
    }

    public static GLFWWindowFocusCallback glfwSetWindowFocusCallback(long window, GLFWWindowFocusCallbackI cb) {
        focusCb = cb;
        return new GLFWWindowFocusCallback(cb);
    }

    public static GLFWWindowIconifyCallback glfwSetWindowIconifyCallback(long window, GLFWWindowIconifyCallbackI cb) {
        iconifyCb = cb;
        return new GLFWWindowIconifyCallback(cb);
    }

    public static GLFWWindowCloseCallback glfwSetWindowCloseCallback(long window, GLFWWindowCloseCallbackI cb) {
        closeCb = cb;
        return new GLFWWindowCloseCallback(cb);
    }

    public static GLFWMonitorCallback glfwSetMonitorCallback(GLFWMonitorCallbackI cb) {
        monitorCb = cb;
        return new GLFWMonitorCallback(cb);
    }

    public static GLFWErrorCallback glfwSetErrorCallback(GLFWErrorCallbackI cb) {
        errorCb = cb;
        return new GLFWErrorCallback(cb);
    }

    public static GLFWDropCallback glfwSetDropCallback(long window, GLFWDropCallbackI cb) {
        dropCb = cb;
        return new GLFWDropCallback(cb);
    }

    // ---- event pump: native ring -> MC callbacks ----

    public static void pollInput() {
        while (popEvent()) {
            int t = eventType();
            int a = eventA();
            int b = eventB();
            double x = eventX();
            double y = eventY();
            switch (t) {
                case EVENT_KEY: {
                    if (b != 0) {
                        Input.keys.set(a);
                    } else {
                        Input.keys.clear(a);
                    }
                    int action = b != 0 ? GLFW_PRESS : GLFW_RELEASE;
                    if (keyCb != null) {
                        keyCb.invoke(WINDOW, a, 0, action, 0);
                    }
                    break;
                }
                case EVENT_MOUSE: {
                    if (b != 0) {
                        Input.buttons.set(a);
                    } else {
                        Input.buttons.clear(a);
                    }
                    int action = b != 0 ? GLFW_PRESS : GLFW_RELEASE;
                    if (mouseCb != null) {
                        mouseCb.invoke(WINDOW, a, action, 0);
                    }
                    break;
                }
                case EVENT_CURSOR: {
                    if (a == 1) {
                        Input.cursorX += x;
                        Input.cursorY += y;
                    } else {
                        Input.cursorX = x;
                        Input.cursorY = y;
                    }
                    if (cursorCb != null) {
                        cursorCb.invoke(WINDOW, Input.cursorX, Input.cursorY);
                    }
                    break;
                }
                case EVENT_SCROLL: {
                    if (scrollCb != null) {
                        scrollCb.invoke(WINDOW, 0.0, y);
                    }
                    break;
                }
                default:
                    break;
            }
            if (charCb != null && t == 4) {
                charCb.invoke(WINDOW, a);
            }
            if (charModsCb != null && t == 4) {
                charModsCb.invoke(WINDOW, a, b);
            }
        }
    }

    private GLFW() { }
}
