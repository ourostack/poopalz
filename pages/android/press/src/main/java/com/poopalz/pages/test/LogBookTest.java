package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Rect;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class LogBookTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The page is taller than the screen, so what isn't there yet may be further down or up. */
    private void see(BySelector what) {
        for (int tries = 0; tries < 16; tries++) {
            if (tries == 0 ? Seen.here(phone, what) : phone.wait(Until.hasObject(what), 1_000)) return;
            // Down the edge, because a finger on the wheel turns it.
            int edge = phone.getDisplayWidth() / 40, high = phone.getDisplayHeight() * 2 / 5, low = phone.getDisplayHeight() * 3 / 5;
            phone.swipe(edge, tries < 8 ? low : high, edge, tries < 8 ? high : low, 20);
        }
        assertTrue("never saw " + what, false);
    }

    private void press(String label) {
        see(By.text(label));
        phone.findObject(By.text(label)).click();
        phone.waitForIdle();
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/logbook-" + name + ".png");
    }

    @Test
    public void addingOneFromEarlier() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/log com.poopalz.pages");
            see(By.text("Your log"));
            see(By.textStartsWith("💩 "));
            picture(look);
            press("Add one from earlier");
            see(By.text("When was it?"));
            picture(look + "-earlier");
            press("Day before");
            press("Show my pals: yes");
            see(By.text("It stays in your private log."));
            // Five places round the ring, which has 13. The words under the wheel are there, so all of it is.
            Rect wheel = phone.findObject(By.desc("Poo wheel")).getVisibleBounds();
            double angle = -5 * 2 * Math.PI / 13;
            phone.click((int) (wheel.exactCenterX() + 0.39 * wheel.width() * Math.sin(angle)), (int) (wheel.exactCenterY() - 0.39 * wheel.width() * Math.cos(angle)));
            see(By.desc("Add it, with #stanky"));
            picture(look + "-picked");
            phone.findObject(By.desc("Add it, with #stanky")).click();
            see(By.textStartsWith("Added to "));
            picture(look + "-added");
            see(By.text("😷 Stanky"));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
