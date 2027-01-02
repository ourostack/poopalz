package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Point;
import android.graphics.Rect;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class MeTooTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The page is taller than the screen, so what isn't there yet may be further down or up. */
    private void see(String words) {
        for (int tries = 0; tries < 12; tries++) {
            if (tries == 0 ? Seen.here(phone, By.text(words)) : phone.wait(Until.hasObject(By.text(words)), 1_000)) return;
            // Down the edge, because a finger on the wheel turns it.
            int edge = phone.getDisplayWidth() / 40, high = phone.getDisplayHeight() * 2 / 5, low = phone.getDisplayHeight() * 3 / 5;
            phone.swipe(edge, tries < 6 ? low : high, edge, tries < 6 ? high : low, 20);
        }
        assertTrue("never saw " + words, false);
    }

    private void press(String label) {
        Press.on(phone, By.text(label), () -> see(label));
        phone.waitForIdle();
    }

    private void sees(String label) {
        assertTrue("never saw " + label, phone.wait(Until.hasObject(By.desc(label)), 10_000));
    }

    /** A place on the ring, in slices from the top. */
    private Point at(int slices) {
        Rect wheel = phone.findObject(By.desc("Poo wheel")).getVisibleBounds();
        double angle = slices * 2 * Math.PI / 13;
        return new Point((int) (wheel.exactCenterX() + 0.39 * wheel.width() * Math.sin(angle)), (int) (wheel.exactCenterY() - 0.39 * wheel.width() * Math.cos(angle)));
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/metoo-" + name + ".png");
    }

    @Test
    public void sayingWhatItWas() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/drop com.poopalz.pages");
            press("One brewing? Warn them\u00a0🚨");
            // A button that has just turned into another one does nothing for a second.
            Thread.sleep(1200);
            press("It's happening!");
            see("What is it?");
            sees("Pick one");
            Rect middle = phone.findObject(By.desc("Pick one")).getVisibleBounds();
            phone.click(middle.centerX(), middle.centerY());
            Thread.sleep(1000);
            assertTrue("a tap on the middle picked something", phone.hasObject(By.desc("Pick one").enabled(false)));
            picture(look);
            // The one it's on already is a pick too.
            phone.click(at(0).x, at(0).y);
            sees("That's it, with #good'ol");
            phone.click(at(-5).x, at(-5).y);
            sees("That's it, with #stanky");
            picture(look + "-picked");
            Press.on(phone, By.desc("That's it, with #stanky"), () -> sees("That's it, with #stanky"));
            see("Flush 🚽");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
