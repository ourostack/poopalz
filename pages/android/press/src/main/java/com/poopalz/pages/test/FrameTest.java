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
public class FrameTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The page is taller than the screen, so what isn't there yet may be further down or up. */
    private void see(String words) {
        for (int tries = 0; tries < 16; tries++) {
            if (tries == 0 ? Seen.here(phone, By.text(words)) : phone.wait(Until.hasObject(By.text(words)), 1_000)) return;
            // Down the edge, because a finger on the wheel turns it.
            int edge = phone.getDisplayWidth() / 40, high = phone.getDisplayHeight() * 2 / 5, low = phone.getDisplayHeight() * 3 / 5;
            phone.swipe(edge, tries < 6 ? low : high, edge, tries < 6 ? high : low, 20);
        }
        assertTrue("never saw " + words, false);
    }

    private void press(String label) throws Exception {
        // A button that has just come does nothing for a second.
        Thread.sleep(1200);
        Press.on(phone, By.text(label), () -> see(label));
        phone.waitForIdle();
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/frame-" + name + ".png");
    }

    @Test
    public void goingBetweenTabs() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            // Nobody is signed in, so the app itself opens on first run. A link still shows the tabs, with made-up people.
            App.start(phone, "-n com.poopalz.pages/.PagesActivity");
            see("Say hi to the pals");
            App.clear(phone);
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/drop com.poopalz.pages");
            see("Feed");
            picture(look);
            press("Pick who gets it");
            press("Maya");
            press("Done");
            see("To Maya");
            press("Feed");
            see("The Toilet");
            assertTrue("never saw which tab is showing", phone.wait(Until.hasObject(By.selected(true).hasDescendant(By.text("Feed"))), 10_000)
                || phone.hasObject(By.selected(true).text("Feed")));
            picture(look + "-feed");
            press("React 🙌");
            see("🙌 You, Maya");
            press("Drop");
            see("To Maya");
            press("Feed");
            see("🙌 You, Maya");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            App.clear(phone);
        }
    }
}
