package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.regex.Pattern;

@RunWith(AndroidJUnit4.class)
public class FirstRunTest {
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
        phone.executeShellCommand("screencap -p /sdcard/firstrun-" + name + ".png");
    }

    private void open(String link) throws Exception {
        phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/" + link + " com.poopalz.pages");
    }

    @Test
    public void youBringAPal() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            // Made-up people, so nobody signs in to the real server. The steps before this one have a text field, which waits for ouro-ui-android#272.
            open("hello?step=pal");
            see("Noa invited you");
            picture(look + "-pal");
            assertTrue("never saw Be pals with Noa", phone.wait(Until.hasObject(By.desc("Be pals with Noa")), 10_000));
            phone.findObject(By.desc("Be pals with Noa")).click();
            see("You and Noa are a duo!");
            see("Want to know when Noa drops one?");
            see("Not now");
            picture(look + "-duo");
            // A button that has just turned into another one does nothing for a second.
            Thread.sleep(1_000);
            press("Yes, ping me");
            assertTrue("Android never asked", phone.wait(Until.hasObject(By.res(Pattern.compile(".*:id/permission_allow_button"))), 30_000));
            phone.findObject(By.res(Pattern.compile(".*:id/permission_allow_button"))).click();
            assertTrue("it stayed on the page", phone.wait(Until.gone(By.text("You and Noa are a duo!")), 30_000));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
