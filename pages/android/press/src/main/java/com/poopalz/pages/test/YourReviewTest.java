package com.poopalz.pages.test;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import android.os.SystemClock;
import android.view.InputDevice;
import android.view.MotionEvent;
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

    /**
     * As somebody flicks who doesn't wait for a card to stop: a short way in 60 ms, and again a tenth of a second later.
     * "phone.swipe" waits for a drawn frame at each step, so on a slow emulator it's too slow to be a flick.
     */
    private void flick(int y, boolean on) {
        float from = phone.getDisplayWidth() * (on ? 0.6f : 0.4f), way = phone.getDisplayWidth() * (on ? -0.2f : 0.2f);
        long down = SystemClock.uptimeMillis();
        touch(down, down, MotionEvent.ACTION_DOWN, from, y);
        for (int step = 1; step <= 6; step++) touch(down, down + step * 10, MotionEvent.ACTION_MOVE, from + way * step / 6, y);
        touch(down, down + 60, MotionEvent.ACTION_UP, from + way, y);
        SystemClock.sleep(100);
    }

    private void touch(long down, long at, int action, float x, float y) {
        SystemClock.sleep(Math.max(0, at - SystemClock.uptimeMillis()));
        MotionEvent event = MotionEvent.obtain(down, at, action, x, y, 0);
        event.setSource(InputDevice.SOURCE_TOUCHSCREEN);
        assertTrue("the touch didn't arrive", InstrumentationRegistry.getInstrumentation().getUiAutomation().injectInputEvent(event, false));
        event.recycle();
    }

    /** Waits until the card stops in the middle. */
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
        StringBuilder there = new StringBuilder();
        for (UiObject2 card : phone.findObject(By.desc("Your 2026, in cards")).findObjects(By.desc(Pattern.compile(".+, .+"))))
            there.append("; ").append(card.getContentDescription()).append(" is at ").append(card.getVisibleBounds().toShortString());
        throw new AssertionError(title + " never stopped in the middle, which is " + middle + there);
    }

    /** There's no card to turn to, so the one that's there stays, in the middle. */
    private void pastTheEnd(int y, boolean on, String title) throws Exception {
        flick(y, on);
        phone.waitForIdle();
        Thread.sleep(700);
        settle(title);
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
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/review com.poopalz.pages");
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
            }
            see(By.text("This one stays private."));
            assertFalse("where you went can be shared", phone.hasObject(By.text("Share this one")));
            picture(look + "-places");
            press("Close");
            // First run, which the app starts with while nobody is signed in.
            see(By.text("Say hi to the pals"));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            App.clear(phone);
        }
    }

    @Test
    public void everyQuickSwipeTurnsACard() throws Exception {
        try {
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/review com.poopalz.pages");
            see(By.descStartsWith("42 poos, "));
            settle("42 poos");
            int y = phone.findObject(By.desc("Your 2026, in cards")).getVisibleCenter().y;
            for (int card = 0; card < 4; card++) flick(y, true);
            settle("3 places");
            pastTheEnd(y, true, "3 places");
            for (int card = 0; card < 2; card++) flick(y, false);
            settle("8:00\u00a0AM");
            for (int card = 0; card < 2; card++) flick(y, false);
            settle("42 poos");
            pastTheEnd(y, false, "42 poos");
        } finally {
            App.clear(phone);
        }
    }
}
