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
public class PoopingAskTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    private void see(String words) {
        assertTrue("never saw " + words, phone.wait(Until.hasObject(By.text(words)), 30_000));
    }

    private void press(String label) {
        see(label);
        phone.findObject(By.text(label)).click();
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/poopingask-" + name + ".png");
    }

    @Test
    public void itSaysWhyItsOnlyOnIPhone() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/pooping com.poopalz.pages");
            see("pooping?");
            see("Only on iPhone");
            see("Here, Poopalz can’t do that without seeing which apps you use, so it doesn’t ask.");
            picture(look);
            press("Back");
            assertTrue("Back stayed on the page", phone.wait(Until.gone(By.text("Only on iPhone")), 30_000));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
