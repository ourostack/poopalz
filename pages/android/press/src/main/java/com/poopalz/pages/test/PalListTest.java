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
public class PalListTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    private void see(String words) {
        assertTrue("never saw " + words, phone.wait(Until.hasObject(By.text(words)), 30_000));
    }

    /** What's further down isn't there to find until the page has moved up. */
    private void scrollTo(String words) {
        for (int tries = 0; tries < 6 && !phone.hasObject(By.text(words)); tries++) swipeUp();
        // What has only just come in may be cut off at the edge.
        swipeUp();
        see(words);
    }

    private void swipeUp() {
        phone.swipe(phone.getDisplayWidth() / 2, phone.getDisplayHeight() * 3 / 4, phone.getDisplayWidth() / 2, phone.getDisplayHeight() / 3, 40);
        phone.waitForIdle();
    }

    /** By what a screen reader says. */
    private void press(String name) {
        phone.findObject(By.desc(name)).click();
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/pallist-" + name + ".png");
    }

    @Test
    public void peopleMoveAsYouAnswerAndAsk() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -n com.poopalz.pages/.PagesActivity -a android.intent.action.VIEW -d poopalz-pages://open/pals");
            see("2 people want in");
            see("Felix 🔥 4");
            picture(look);
            press("Not now, Kim");
            see("Someone wants in");
            press("Be pals with Noa");
            see("Your pals (3)");
            scrollTo("Add");
            picture(look + "-further");
            press("Add Lee");
            scrollTo("On Poopalz, hasn't said yes yet");
            picture(look + "-asked");
            phone.executeShellCommand("am force-stop com.poopalz.pages");
        }
    }
}
