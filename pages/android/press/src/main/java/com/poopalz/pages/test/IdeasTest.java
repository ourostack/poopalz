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
public class IdeasTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    private void see(String words) {
        assertTrue("never saw " + words, phone.wait(Until.hasObject(By.text(words)), 30_000));
    }

    @Test
    public void sayingWhereTheBoardIs() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/ideas com.poopalz.pages");
            see("Got an idea?");
            see("The idea board isn’t here yet. It’s in Poopalz on iPhone, under Me.");
            phone.waitForIdle();
            Thread.sleep(700);
            phone.executeShellCommand("screencap -p /sdcard/ideas-" + look + ".png");
            Press.on(phone, By.text("Back"), () -> see("Back"));
            assertTrue("Back did nothing", phone.wait(Until.gone(By.text("Got an idea?")), 10_000));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
