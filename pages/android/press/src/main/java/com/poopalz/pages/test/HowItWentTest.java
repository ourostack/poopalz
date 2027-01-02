package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Point;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class HowItWentTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The page is taller than the screen, so what isn't there yet may be further down or up. */
    private void see(BySelector part) {
        for (int tries = 0; tries < 16; tries++) {
            if (tries == 0 ? Seen.here(phone, part) : phone.wait(Until.hasObject(part), 1_000)) return;
            int middle = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight() * 2 / 5, low = phone.getDisplayHeight() * 3 / 5;
            phone.swipe(middle, tries < 8 ? low : high, middle, tries < 8 ? high : low, 20);
        }
        assertTrue("never saw " + part, false);
    }

    private void press(BySelector part) {
        int middle = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight();
        for (int tries = 0; tries < 6; tries++) {
            see(part);
            Point at = Still.wait(phone, part);
            if (at == null) continue;
            // The page goes on under the phone's own buttons, where a tap would be theirs. Its last button stops just above them.
            if (at.y < phone.findObject(By.res("com.android.systemui", "home")).getVisibleBounds().top) {
                phone.click(at.x, at.y);
                phone.waitForIdle();
                return;
            }
            phone.swipe(middle, high * 3 / 5, middle, high * 2 / 5, 60);
        }
        throw new AssertionError("never got to " + part);
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/howitwent-" + name + ".png");
    }

    @Test
    public void sayingHowItWent() throws Exception {
        BySelector four = By.desc("Type 4: Smooth and soft, like a snake");
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/how com.poopalz.pages");
            see(By.text("How'd it go?"));
            picture(look);
            press(four);
            see(By.text("Type 4: smooth and soft, like a snake"));
            // Android hears about each part on its own, so this can come just after the words.
            assertTrue("the shape doesn't say it's picked", phone.wait(Until.hasObject(By.desc("Type 4: Smooth and soft, like a snake").checked(true)), 10_000));
            press(By.text("Blood"));
            see(By.text("✓ Blood"));
            press(By.text("☕️ Coffee"));
            see(By.text("✓ ☕️ Coffee"));
            picture(look + "-picked");
            press(By.text("🥣 Pick who…"));
            see(By.text("Who can see this one?"));
            press(By.text("Felix (@felix)"));
            see(By.text("✓ Felix (@felix)"));
            picture(look + "-bowl");
            press(By.text("Show them"));
            see(By.text("🥣 Shown to Felix"));
            press(By.text("Delete this poo"));
            see(By.text("Keep it"));
            picture(look + "-deleting");
            press(By.text("Keep it"));
            see(By.text("Delete this poo"));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
