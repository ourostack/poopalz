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
}
