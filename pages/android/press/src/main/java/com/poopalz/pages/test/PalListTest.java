package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Point;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.StaleObjectException;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.UiObject2;
import androidx.test.uiautomator.Until;
import java.util.Objects;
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
            if (phone.wait(Until.hasObject(what), tries == 0 ? 5_000 : 1_000)) return;
            boolean down = tries < 10;
            phone.swipe(across, down ? low : high, across, down ? high : low, 40);
        }
        throw new AssertionError("never saw " + what);
    }

    private void see(String words) {
        find(By.text(words));
    }

    /** Where it is once the page has stopped moving, or nothing if it has moved off the screen. */
    private Point settled(BySelector what) throws Exception {
        Point was = null;
        for (int tries = 0; tries < 20; tries++) {
            Point now = null;
            try {
                UiObject2 found = phone.findObject(what);
                if (found != null) now = found.getVisibleCenter();
            } catch (StaleObjectException drawnAgain) { }
            if (tries > 0 && Objects.equals(now, was)) return now;
            was = now;
            Thread.sleep(250);
        }
        throw new AssertionError(what + " never stopped moving");
    }

    private void press(BySelector what) throws Exception {
        int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight();
        for (int tries = 0; tries < 6; tries++) {
            find(what);
            Point at = settled(what);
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

    private void open(String page, String first) throws Exception {
        // A new start each time, so the page is as it was made up.
        phone.executeShellCommand("pm clear com.poopalz.pages");
        phone.executeShellCommand("am start -W -n com.poopalz.pages/.PagesActivity -a android.intent.action.VIEW -d poopalz-pages://open/" + page);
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
        phone.executeShellCommand("pm clear com.poopalz.pages");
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

            open("pals", "2 people want in");
            press(By.text("Add a pal"));
            BySelector field = By.clazz("android.widget.EditText");
            find(field);
            phone.findObject(field).setText("zoe4you");
            picture(look + "-add");
            press(By.text("Add pal"));
            see("Your pals (3)");

            open("pals?invite=zoe4you", "Add a pal?");
            picture(look + "-invited");
            press("Add pal, Zoe");
            see("Your pals (3)");
        }
    }
}
