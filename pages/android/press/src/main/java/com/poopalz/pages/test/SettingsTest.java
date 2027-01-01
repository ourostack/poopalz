package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class SettingsTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The page is taller than the screen, so what isn't there yet may be further down or up. */
    private void see(String words) {
        int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight() * 3 / 10, low = phone.getDisplayHeight() * 7 / 10;
        for (int tries = 0; tries < 24; tries++) {
            if (phone.wait(Until.hasObject(By.text(words)), tries == 0 ? 5_000 : 1_000)) return;
            boolean down = tries < 12;
            phone.swipe(across, down ? low : high, across, down ? high : low, 20);
        }
        assertTrue("never saw " + words, false);
    }

    private void press(String label) {
        see(label);
        phone.findObject(By.text(label)).click();
        phone.waitForIdle();
    }

    private void open(String page, String first) throws Exception {
        phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/" + page + " com.poopalz.pages");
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
            open("settings?show=sources", "Where our health facts come from");
            picture(look + "-sources");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
