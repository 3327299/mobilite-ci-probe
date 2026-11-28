package org.lwjgl;

import java.util.HashSet;
import java.util.Set;

/**
 * Records every "not implemented yet" hit. A stub that silently returns 0 is
 * worse than a crash: the game keeps running with no picture and no clue.
 * So unimplemented entry points throw, and the first hit is printed once.
 */
public final class MobiShim {

    private static final Set<String> HIT = new HashSet<String>();

    public static RuntimeException nyi(String what) {
        if (HIT.add(what)) {
            System.err.println("[MobiShim] not implemented: " + what);
        }
        return new NotImplemented(what);
    }

    public static void warn(String what) {
        if (HIT.add("w:" + what)) {
            System.err.println("[MobiShim] " + what);
        }
    }

    public static int hitCount() {
        return HIT.size();
    }

    public static final class NotImplemented extends RuntimeException {
        public NotImplemented(String what) {
            super("LWJGL shim not implemented: " + what);
        }
    }

    private MobiShim() { }
}
