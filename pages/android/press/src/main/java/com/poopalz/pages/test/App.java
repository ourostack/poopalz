package com.poopalz.pages.test;

import android.os.SystemClock;
import androidx.test.uiautomator.UiDevice;

final class App {
    private App() {}

    /** Opens a page, with what "am start" needs to know. "-W" waits for the page, and would wait forever for one that never comes (#796). */
    static void start(UiDevice phone, String page) throws java.io.IOException {
        phone.executeShellCommand("timeout 30 am start -W " + page);
    }

    /**
     * Makes the app as new as a fresh install. A second later Android tidies up what was open, and ends the app even if it has been opened again by then (#796),
     * so this returns once that's over.
     */
    static void clear(UiDevice phone) throws java.io.IOException {
        phone.executeShellCommand("pm clear com.poopalz.pages");
        SystemClock.sleep(2_000);
    }
}
