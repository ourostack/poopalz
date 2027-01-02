package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.regex.Pattern;

@RunWith(AndroidJUnit4.class)
public class FirstRunTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The keyboard can be over the lower half, so this looks further down, and then up, with a finger by the edge above it. */
    private void find(BySelector what) {
        int edge = phone.getDisplayWidth() / 40, high = phone.getDisplayHeight() / 5, low = phone.getDisplayHeight() * 9 / 20;
        for (int tries = 0; tries < 16; tries++) {
            if (tries == 0 ? Seen.here(phone, what) : phone.wait(Until.hasObject(what), 1_000)) return;
            boolean down = tries < 6;
            phone.swipe(edge, down ? low : high, edge, down ? high : low, 40);
        }
        throw new AssertionError("never saw " + what);
    }

    private void see(String words) {
        find(By.text(words));
    }

    private void press(BySelector what) {
        Press.on(phone, what, () -> find(what));
    }

    private void press(String label) {
        press(By.text(label));
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/firstrun-" + name + ".png");
    }

    private void open(String link) throws Exception {
        App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/" + link + " com.poopalz.pages");
    }

    @Test
    public void youSayHiPickANameAndBringAPal() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            open("hello");
            see("Because sharing is caring.");
            picture(look);
            press("Say hi to the pals");
            see("Who goes there?");
            picture(look + "-address");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            App.clear(phone);

            // Made-up people from here, so nobody signs in to the real server.
            open("hello?step=pal");
            press("Type their handle or code");
            find(By.clazz("android.widget.EditText"));
            phone.findObject(By.clazz("android.widget.EditText")).setText("@maya");
            press("Add pal");
            see("You've asked");
            picture(look + "-asked");
            App.clear(phone);

            open("hello?step=name");
            see("What should your pals call you?");
            picture(look + "-name");
            press("That's me");
            see("Noa invited you");
            picture(look + "-pal");
            press(By.desc("Be pals with Noa"));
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
            App.clear(phone);
        }
    }
}
