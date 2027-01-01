package com.poopalz.pages.test;

import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.StaleObjectException;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.UiObject2;

final class Press {
    private Press() {}

    /** A page can be drawn again between seeing a button and pressing it, so this looks for it again when it has gone. */
    static void on(UiDevice phone, BySelector button, Runnable see) {
        for (int tries = 0; tries < 5; tries++) {
            see.run();
            Still.wait(phone, button);
            UiObject2 found = phone.findObject(button);
            if (found == null) continue;
            try {
                found.click();
                return;
            } catch (StaleObjectException gone) {
                // It went before the finger came down, so nothing was pressed.
            }
        }
        throw new AssertionError("it kept going away: " + button);
    }
}
