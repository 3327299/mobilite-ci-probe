package org.lwjgl.util.tinyfd;

/** No native dialogs on iOS; MC only uses this for crash popups. */
public final class TinyFileDialogs {

    public static boolean tinyfd_messageBox(CharSequence title, CharSequence message,
            CharSequence dialogType, CharSequence iconType, boolean defaultInput) {
        System.err.println("[tinyfd] " + title + ": " + message);
        return true;
    }

    private TinyFileDialogs() { }
}
