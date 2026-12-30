package io.github.crayonl.rebornowl;

/**
 * Debug menu labels.
 *
 * The host application already provides English labels.
 * No translation is necessary.
 */
public final class DebugLabels {

    private DebugLabels() {}

    /**
     * Preserve the original English label.
     *
     * @param key Original label
     * @return Original English label, or null if input is null
     */
    public static String translate(String key) {
        return key;
    }

    public static int size() {
        return 0;
    }
}
