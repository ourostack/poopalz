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
public class ToiletTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    private void see(String words) {
        assertTrue("never saw " + words, phone.wait(Until.hasObject(By.text(words)), 30_000));
    }

    private void press(String label) {
        Press.on(phone, By.text(label), () -> see(label));
    }

    /** The row's last words are below the screen on a small phone. */
    private void scrollTo(String words) {
        for (int tries = 0; tries < 8; tries++) {
            if (Seen.here(phone, By.text(words))) return;
            int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight();
            phone.swipe(across, high * 7 / 10, across, high * 4 / 10, 30);
        }
        throw new AssertionError("never saw " + words);
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/toilet-" + name + ".png");
    }

    @Test
    public void aReactionChangesTheRow() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/toilet com.poopalz.pages");
            see("dropped a stanky one · 6 minutes ago");
            see("“Open a window. Open them all.”");
            see("🙌 Maya");
            picture(look);
            press("React 🙌");
            see("🙌 You, Maya");
            picture(look + "-reacted");
            press("Take back 🙌");
            see("🙌 Maya");
            press("Me too!");
            press("Never mind");
            Press.on(phone, By.desc("Barge in on Felix"), () -> assertTrue("never saw Barge in", phone.wait(Until.hasObject(By.desc("Barge in on Felix")), 30_000)));
            see("Felix's loo");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            App.clear(phone);
        }
    }

    /** Sam's own feed, from a server that PressedBrain.swift makes up. */
    @Test
    public void somebodySignedInSeesTheirOwn() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/toilet?as=sam com.poopalz.pages");
            see("“Never trust the green salsa.”");
            assertTrue("somebody signed in saw a made-up drop", !phone.hasObject(By.text("“Open a window. Open them all.”")));
            picture("signedin-" + look);
            press("React 🙌");
            see("🙌 You");
            Press.on(phone, By.text("Show older"), () -> scrollTo("Show older"));
            // Maya's says "Take back" by now, so this is Felix's.
            Press.on(phone, By.text("React 🙌"), () -> scrollTo("React 🙌"));
            scrollTo("Couldn’t send that reaction");
            picture("signedin-failed-" + look);
            App.clear(phone);
        }
    }
}
