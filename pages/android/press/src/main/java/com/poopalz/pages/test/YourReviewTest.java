package com.poopalz.pages.test;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.StaleObjectException;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.UiObject2;
import androidx.test.uiautomator.Until;
import java.util.regex.Pattern;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class YourReviewTest {
    /** Android's own list of where to share to. */
    private static final BySelector CHOOSER = By.pkg(Pattern.compile("android|com\\.android\\.intentresolver"));

    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    private void see(BySelector what) {
        assertTrue("never saw " + what, phone.wait(Until.hasObject(what), 30_000));
    }

    private void press(String label) {
        see(By.text(label));
        phone.findObject(By.text(label)).click();
    }

    /** From well inside, because a swipe from the edge goes back. */
    private void swipe() {
        int y = phone.findObject(By.desc("Your 2026, in cards")).getVisibleCenter().y;
        phone.swipe(phone.getDisplayWidth() * 4 / 5, y, phone.getDisplayWidth() / 5, y, 15);
        phone.waitForIdle();
    }

    /** Waits until the card stops in the middle. A swipe while it's still sliding only finishes that slide. */
    private void settle(String title) throws Exception {
        int middle = phone.findObject(By.desc("Your 2026, in cards")).getVisibleCenter().x;
        for (int tries = 0; tries < 100; tries++) {
            try {
                UiObject2 card = phone.findObject(By.descStartsWith(title + ", "));
                if (card != null && Math.abs(card.getVisibleCenter().x - middle) <= 1) return;
            } catch (StaleObjectException moved) {
                // Found as it was drawn again, so look once more.
            }
            Thread.sleep(100);
        }
        throw new AssertionError(title + " never stopped in the middle");
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/yourreview-" + name + ".png");
    }

    @Test
    public void goingThroughTheCards() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/review com.poopalz.pages");
            see(By.text("Your 2026"));
            see(By.descStartsWith("42 poos, "));
            picture(look);
            press("Share this one");
            see(CHOOSER);
            picture(look + "-sharing");
            phone.pressBack();
            assertTrue("sharing never closed", phone.wait(Until.gone(CHOOSER), 10_000));
            see(By.text("Share this one"));
            for (String title : new String[] {"Stanky", "8:00\u00a0AM", "9 days running", "3 places"}) {
                swipe();
                see(By.descStartsWith(title + ", "));
                settle(title);
            }
            see(By.text("This one stays private."));
            assertFalse("where you went can be shared", phone.hasObject(By.text("Share this one")));
            picture(look + "-places");
            press("Close");
            // Drop, which the app starts with.
            see(By.text("To all 2 pals"));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
