package org.lwjgl.opengl;

/**
 * Only the extension flags MC actually reads. They default to false: claiming
 * an extension the ES driver does not have would push MC down a code path that
 * cannot work, so "absent" is the honest answer until proved otherwise.
 */
public class GLCapabilities {

    public boolean GL_ARB_debug_output;
    public boolean GL_ARB_timer_query;
    public boolean GL_KHR_debug;
}
