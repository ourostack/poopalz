package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Point;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.After;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class SettingsTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The page is taller than the screen, so what isn't there yet may be further down or up. */
    private void see(String words) {
        int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight() * 3 / 10, low = phone.getDisplayHeight() * 7 / 10;
        for (int tries = 0; tries < 24; tries++) {
            if (tries == 0 ? Seen.here(phone, By.text(words)) : phone.wait(Until.hasObject(By.text(words)), 1_000)) return;
            boolean down = tries < 12;
            phone.swipe(across, down ? low : high, across, down ? high : low, 20);
        }
        assertTrue("never saw " + words, false);
    }

    private void press(String label) throws Exception {
        int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight();
        for (int tries = 0; tries < 6; tries++) {
            see(label);
            Point at = Still.wait(phone, By.text(label));
            if (at == null) continue;
            // The page goes on under the phone's own buttons at the bottom, and a press there is theirs.
            if (at.y < high * 9 / 10) {
                phone.click(at.x, at.y);
                phone.waitForIdle();
                return;
            }
            phone.swipe(across, high * 6 / 10, across, high * 4 / 10, 60);
        }
        throw new AssertionError("never got to " + label);
    }

    /** So that what fails here doesn't fail the next page too. */
    @After
    public void leaveNothingOpen() throws Exception {
        App.clear(phone);
    }

    private void open(String page, String first) throws Exception {
        App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/" + page + " com.poopalz.pages");
        assertTrue(page + " never opened", phone.wait(Until.hasObject(By.text(first)), 30_000));
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/settings-" + name + ".png");
    }

    @Test
    public void itAsksBeforeAnythingIsLost() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            open("settings", "Settings");
            picture(look);
            press("Turn off backup");
            see("Stop backing up?");
            picture(look + "-question");
            press("Cancel");
            press("Turn off backup");
            press("Stop");
            see("Turn on backup");
            press("Turn off reports");
            see("Turn on reports");
            press("Delete all log data");
            press("Delete log");
            see("Your log is gone. Fresh start!");
            press("Set up “pooping?”");
            see("Only on iPhone");
            press("Back");
            see("Your log, your business");
            // Nobody is signed in here, so our server hears nothing.
            press("Sign out");
            see("Sign out?");
            // A button that has just turned into another one does nothing for a second.
            Thread.sleep(1_200);
            press("Sign out");
            see("Who goes there?");
            open("settings?show=sources", "Where our health facts come from");
            picture(look + "-sources");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            App.clear(phone);
        }
    }
}
