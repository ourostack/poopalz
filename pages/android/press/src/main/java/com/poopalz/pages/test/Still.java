package com.poopalz.pages.test;

import android.graphics.Point;
import android.graphics.Rect;
import android.os.SystemClock;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.StaleObjectException;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.UiObject2;
import java.util.Objects;

final class Still {
    private Still() {}

    /**
     * Where a button is once it has been in one place for a second, or nothing if it has been off the screen that long. On a page that's still gliding, a tap stops the page and presses nothing.
     * The second is for a page pulled past its end, which springs back without the button's place changing.
     */
    static Point wait(UiDevice phone, BySelector button) {
        long end = SystemClock.uptimeMillis() + 15_000, since = SystemClock.uptimeMillis();
        Rect was = null;
        while (SystemClock.uptimeMillis() < end) {
            Rect now = null;
            try {
                UiObject2 found = phone.findObject(button);
                if (found != null) now = found.getVisibleBounds();
            } catch (StaleObjectException drawnAgain) { }
            if (!Objects.equals(now, was)) since = SystemClock.uptimeMillis();
            else if (SystemClock.uptimeMillis() - since >= 1_000) return now == null ? null : new Point(now.centerX(), now.centerY());
            was = now;
            SystemClock.sleep(50);
        }
        throw new AssertionError("never came to rest: " + button);
    }
}
