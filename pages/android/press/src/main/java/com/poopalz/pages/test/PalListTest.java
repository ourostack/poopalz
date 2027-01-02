package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Point;
import android.view.accessibility.AccessibilityNodeInfo;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.After;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class PalListTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** What's further down or up isn't there to find until the page has moved. */
    private void find(BySelector what) {
        int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight() * 3 / 10, low = phone.getDisplayHeight() * 7 / 10;
        for (int tries = 0; tries < 24; tries++) {
            if (tries == 0 ? Seen.here(phone, what) : phone.wait(Until.hasObject(what), 1_000)) return;
            boolean down = tries < 10;
            phone.swipe(across, down ? low : high, across, down ? high : low, 40);
        }
        throw new AssertionError("never saw " + what);
    }

    private void see(String words) {
        find(By.text(words));
    }

    private void press(BySelector what) throws Exception {
        int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight();
        for (int tries = 0; tries < 6; tries++) {
            find(what);
            Point at = Still.wait(phone, what);
            if (at == null) continue;
            // The page goes on under the phone's own buttons at the bottom, and a press there is theirs.
            if (at.y < high * 9 / 10) {
                phone.click(at.x, at.y);
                phone.waitForIdle();
                return;
            }
            phone.swipe(across, high * 6 / 10, across, high * 4 / 10, 60);
        }
        throw new AssertionError("never got to " + what);
    }

    /** By what a screen reader says. */
    private void press(String name) throws Exception {
        press(By.desc(name));
    }

    /** The field itself says what's wrong with it. The words drawn under it are hidden from a screen reader, and so from {@link #see}. */
    private void hearWrong(String words) throws Exception {
        CharSequence said = null;
        for (int tries = 0; tries < 20; tries++) {
            AccessibilityNodeInfo field = fieldIn(InstrumentationRegistry.getInstrumentation().getUiAutomation().getRootInActiveWindow());
            if (field != null && field.refresh()) said = field.getError();
            if (said != null && words.contentEquals(said)) return;
            Thread.sleep(250);
        }
        throw new AssertionError("the field says " + said + " is wrong, not " + words);
    }

    private static AccessibilityNodeInfo fieldIn(AccessibilityNodeInfo part) {
        if (part == null || "android.widget.EditText".contentEquals(String.valueOf(part.getClassName()))) return part;
        for (int i = 0; i < part.getChildCount(); i++) {
            AccessibilityNodeInfo field = fieldIn(part.getChild(i));
            if (field != null) return field;
        }
        return null;
    }

    private void open(String page, String first) throws Exception {
        // A new start each time, so the page is as it was made up.
        App.clear(phone);
        App.start(phone, "-n com.poopalz.pages/.PagesActivity -a android.intent.action.VIEW -d poopalz-pages://open/" + page);
        assertTrue(page + " never opened", phone.wait(Until.hasObject(By.text(first)), 30_000));
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/pallist-" + name + ".png");
    }

    /** So that what fails here doesn't fail the next page too. */
    @After
    public void leaveNothingOpen() throws Exception {
        App.clear(phone);
    }

    @Test
    public void peopleMoveAsYouAnswerAndAsk() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            open("pals", "2 people want in");
            picture(look);
            press("Not now, Kim");
            see("Someone wants in");
            press("Be pals with Noa");
            see("Your pals (3)");
            press("More about Felix");
            press("Remove Felix");
            see("Remove Felix?");
            picture(look + "-question");
            press(By.text("Remove"));
            see("Your pals (2)");
            press("Add Lee");
            see("On Poopalz, hasn't said yes yet");
            picture(look + "-asked");

            press(By.text("Add a pal"));
            BySelector field = By.clazz("android.widget.EditText");
            press(field);
            phone.findObject(field).setText("nobody");
            phone.pressEnter();
            picture(look + "-adding");
            hearWrong("Nobody has that handle.");
            phone.findObject(field).setText("gustotal");
            phone.pressEnter();
            see("Gus");

            open("pals?invite=zoe4you", "Add a pal?");
            picture(look + "-invited");
            press("Add pal, Zoe");
            see("Your pals (3)");
        }
    }
}
