package com.poopalz.pages.test;

import android.content.res.Resources;
import android.graphics.Point;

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
                if (isUnderTheBar(phone, found)) {
                    lift(phone);
                    continue;
                }
                found.click();
                return;
            } catch (StaleObjectException gone) {
                // It went before the finger came down, so nothing was pressed.
            }
        }
        throw new AssertionError("it kept going away, or stayed under the phone's own buttons: " + button);
    }

    /** A page goes on behind the phone's own Back and Home, which take a press meant for a button there. */
    private static boolean isUnderTheBar(UiDevice phone, UiObject2 button) {
        Resources system = Resources.getSystem();
        int bar = system.getDimensionPixelSize(system.getIdentifier("navigation_bar_height", "dimen", "android"));
        return button.getVisibleCenter().y >= phone.getDisplayHeight() - bar;
    }

    /** Up a little by the edge, where there's no wheel to turn. It ends still, so the page doesn't glide on. */
    private static void lift(UiDevice phone) {
        int edge = phone.getDisplayWidth() / 40, high = phone.getDisplayHeight() * 2 / 5, low = phone.getDisplayHeight() * 3 / 5;
        Point end = new Point(edge, high);
        phone.swipe(new Point[] {new Point(edge, low), end, end, end}, 20);
    }
}
