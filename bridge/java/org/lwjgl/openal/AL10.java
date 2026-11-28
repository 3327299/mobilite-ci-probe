package org.lwjgl.openal;

import java.nio.ByteBuffer;
import java.nio.FloatBuffer;
import java.nio.IntBuffer;

/** Every AL 1.0 call succeeds and does nothing. */
public final class AL10 {

    private static int nextBuffer = 1;
    private static int nextSource = 1001;

    public static int alGetError() {
        return 0;
    }

    public static void alEnable(int capability) { }

    public static void alGenBuffers(IntBuffer buffers) {
        for (int i = 0; i < buffers.remaining(); i++) {
            buffers.put(buffers.position() + i, nextBuffer++);
        }
    }

    public static void alDeleteBuffers(IntBuffer buffers) { }

    public static void alGenBuffers(int[] buffers) {
        for (int i = 0; i < buffers.length; i++) {
            buffers[i] = nextBuffer++;
        }
    }

    public static void alDeleteBuffers(int[] buffers) { }

    public static void alGenSources(int[] sources) {
        for (int i = 0; i < sources.length; i++) {
            sources[i] = nextSource++;
        }
    }

    public static void alDeleteSources(int[] sources) { }

    public static void alBufferData(int buffer, int format, ByteBuffer data, int frequency) { }

    public static void alSourcei(int source, int param, int value) { }

    public static void alSourcef(int source, int param, float value) { }

    public static void alSourcefv(int source, int param, FloatBuffer values) { }

    public static void alSourcefv(int source, int param, float[] values) { }

    public static int alGetSourcei(int source, int param) {
        return 0;
    }

    public static void alSourcePlay(int source) { }

    public static void alSourceStop(int source) { }

    public static void alSourcePause(int source) { }

    public static void alSourceQueueBuffers(int source, int[] buffers) { }

    public static void alSourceUnqueueBuffers(int source, int[] buffers) { }

    public static void alListenerf(int param, float value) { }

    public static void alListener3f(int param, float v1, float v2, float v3) { }

    public static void alListenerfv(int param, FloatBuffer values) { }

    public static void alListenerfv(int param, float[] values) { }

    private AL10() { }
}
