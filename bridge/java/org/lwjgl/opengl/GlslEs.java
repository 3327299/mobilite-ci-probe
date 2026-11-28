package org.lwjgl.opengl;

import java.util.regex.Pattern;

/**
 * Rewrites MC's GLSL 150 shaders into GLSL 300 es.
 *
 * MC 1.21 already writes modern style (in/out, texture(), its own fragment
 * output variable), so the gap is mostly the version line plus precision
 * qualifiers. Anything ES 3.0 cannot express at all is left in place - the
 * driver then reports it through glGetShaderInfoLog instead of us guessing.
 */
public final class GlslEs {

    public static final int GL_VERTEX_SHADER = 0x8B31;
    public static final int GL_FRAGMENT_SHADER = 0x8B30;

    private static final Pattern VERSION_LINE =
            Pattern.compile("(?m)^\\s*#version\\s+.*$");
    private static final Pattern EXTENSION_LINE =
            Pattern.compile("(?m)^\\s*#extension\\s+GL_ARB_.*$");
    private static final Pattern ATTRIB_LOCATION =
            Pattern.compile("layout\\s*\\(\\s*location\\s*=\\s*\\d+\\s*\\)\\s*");

    public static String translate(CharSequence source, int shaderType) {
        if (source == null) {
            return "";
        }
        String s = source.toString();
        boolean fragment = shaderType == GL_FRAGMENT_SHADER;

        s = EXTENSION_LINE.matcher(s).replaceAll("");
        s = ATTRIB_LOCATION.matcher(s).replaceAll("");

        String header = "#version 300 es\nprecision highp float;\nprecision highp int;\n";
        if (VERSION_LINE.matcher(s).find()) {
            s = VERSION_LINE.matcher(s).replaceFirst(header.trim());
        } else {
            s = header + s;
        }

        s = s.replace("texture2DProj(", "textureProj(")
             .replace("texture2D(", "texture(")
             .replace("textureCube(", "texture(")
             .replace("texture2DLod(", "textureLod(")
             .replace("attribute ", "in ")
             .replace("varying ", fragment ? "in " : "out ");

        if (fragment && s.contains("gl_FragColor")) {
            s = s.replace("gl_FragColor", "mobiFragColor");
            s = s.replaceFirst("precision highp int;\n",
                    "precision highp int;\nout highp vec4 mobiFragColor;\n");
        }

        return s;
    }

    private GlslEs() { }
}
