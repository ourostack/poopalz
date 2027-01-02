package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Point;
import android.graphics.Rect;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.regex.Pattern;

@RunWith(AndroidJUnit4.class)
public class WheelTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    /** The page is taller than the screen, so what isn't there yet may be further down or up. */
    private void see(String words) {
        for (int tries = 0; tries < 12; tries++) {
            if (tries == 0 ? Seen.here(phone, By.text(words)) : phone.wait(Until.hasObject(By.text(words)), 1_000)) return;
            // Down the edge, because a finger on the wheel turns it.
            int edge = phone.getDisplayWidth() / 40, high = phone.getDisplayHeight() * 2 / 5, low = phone.getDisplayHeight() * 3 / 5;
            phone.swipe(edge, tries < 6 ? low : high, edge, tries < 6 ? high : low, 20);
        }
        assertTrue("never saw " + words, false);
    }

    private void press(String label) {
        Press.on(phone, By.text(label), () -> see(label));
        phone.waitForIdle();
    }

    private void sideBySide(String one, String other) {
        see(one);
        see(other);
        int apart = phone.findObject(By.text(one)).getVisibleCenter().y - phone.findObject(By.text(other)).getVisibleCenter().y;
        assertTrue("not side by side: " + one + " and " + other, Math.abs(apart) < 12);
    }

    private void sees(String label) {
        assertTrue("never saw " + label, phone.wait(Until.hasObject(By.desc(label)), 10_000));
    }

    /** A place on the ring, in slices from the top. */
    private Point at(int slices) { return at(slices, 0.39); }

    private Point at(int slices, double out) {
        Rect wheel = phone.findObject(By.desc("Poo wheel")).getVisibleBounds();
        double angle = slices * 2 * Math.PI / 13;
        return new Point((int) (wheel.exactCenterX() + out * wheel.width() * Math.sin(angle)), (int) (wheel.exactCenterY() - out * wheel.width() * Math.cos(angle)));
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/wheel-" + name + ".png");
    }

    @Test
    public void droppingOne() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/drop com.poopalz.pages");
            see("To all 2 pals");
            picture(look);
            // He wakes, moves and says things, and is still there after a poke and a pull.
            phone.wait(Until.hasObject(By.descStartsWith("Your poo")), 10_000);
            Rect him = phone.findObject(By.descStartsWith("Your poo")).getVisibleBounds();
            phone.click(him.centerX(), him.centerY());
            picture(look + "-poked");
            phone.swipe(him.centerX(), him.centerY(), him.centerX() + him.width() / 4, him.centerY(), 30);
            assertTrue("he left", phone.wait(Until.hasObject(By.descStartsWith("Your poo")), 10_000));
            // By its inner edge, where a square middle would reach.
            Point inner = at(-5, 0.33);
            phone.click(inner.x, inner.y);
            sees("Send, with #stanky");
            // Its name shows before it has come to rest.
            Thread.sleep(1200);
            // The last two stand still, because a finger that lifts as it moves is a flick.
            phone.swipe(new Point[] {at(0), at(-2), at(-2), at(-2)}, 40);
            sees("Send, with #splash");
            phone.click(at(-2).x, at(-2).y);
            see("“Bada-Bing, Bada-Boom, Sam has cleared the room 😷💩”");
            press("🎲 Another line");
            see("“🕯️ Sam needs a candle. Maybe two.\u00a0😷”");
            sideBySide("🎲 Another line", "Write your own");
            sideBySide("To all 2 pals", "Pick who gets it");
            press("Pick who gets it");
            press("Maya");
            see("To Maya");
            picture(look + "-picking");
            press("Done");
            for (int tries = 0; tries < 6 && !phone.hasObject(By.desc("Send, with #stanky")); tries++) phone.swipe(20, phone.getDisplayHeight() * 2 / 5, 20, phone.getDisplayHeight() * 3 / 5, 20);
            Still.wait(phone, By.desc("Send, with #stanky"));
            phone.findObject(By.desc("Send, with #stanky")).click();
            press("Flush 🚽");
            see("Quick question, just down there. No ads. Ever.");
            see("Want to know when your pals poo?");
            see("Not now");
            picture(look + "-pings");
            press("Yes, ping me");
            assertTrue("Android never asked", phone.wait(Until.hasObject(By.res(Pattern.compile(".*:id/permission_allow_button"))), 30_000));
            phone.findObject(By.res(Pattern.compile(".*:id/permission_allow_button"))).click();
            assertTrue("the question stayed", phone.wait(Until.gone(By.text("Want to know when your pals poo?")), 30_000));
            assertTrue("never asked how it was", phone.wait(Until.hasObject(By.textStartsWith("How was the one")), 30_000));
            // Opened again by a link that names a kind, it still knows the last line sent.
            Thread.sleep(1000);
            phone.executeShellCommand("am force-stop com.poopalz.pages");
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/drop?kind=stanky&idea=yours com.poopalz.pages");
            sees("Send, with #stanky");
            see("“🦨 A skunk just complimented Sam.\u00a0😷”");
            see("Your idea: a poo with a little hat");
            picture(look + "-idea");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            App.clear(phone);
        }
    }

    /** It says so in the loo, and then on the page for as long as one waits. */
    @Test
    public void withNoSignal() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/drop?kind=stanky&signal=none com.poopalz.pages");
            sees("Send, with #stanky");
            Still.wait(phone, By.desc("Send, with #stanky"));
            phone.findObject(By.desc("Send, with #stanky")).click();
            // It's only said for a few seconds, so there's no time to look for it down the page.
            assertTrue("never said it waits", phone.wait(Until.hasObject(By.text("Will tell your pals when you're back online with Poopalz open.")), 10_000));
            picture(look + "-no-signal-loo");
            press("Flush 🚽");
            see("1 drop waiting to tell your pals");
            picture(look + "-no-signal");
            App.clear(phone);
        }
    }

    /** A pal who has just been drops in, and he tells you. */
    @Test
    public void aVisit() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/drop?visit=yes com.poopalz.pages");
            assertTrue("nobody visited", phone.wait(Until.hasObject(By.descStartsWith("Your poo, with Felix’s #stanky, from ")), 30_000));
            Thread.sleep(1500);
            picture(look + "-visit");
            App.clear(phone);
        }
    }

    @Test
    public void standingStill() throws Exception {
        phone.executeShellCommand("settings put global animator_duration_scale 0");
        try {
            phone.executeShellCommand("cmd uimode night no");
            App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/drop com.poopalz.pages");
            see("To all 2 pals");
            assertTrue("he isn't there", phone.wait(Until.hasObject(By.descStartsWith("Your poo")), 10_000));
            picture("still-light");
        } finally {
            phone.executeShellCommand("settings put global animator_duration_scale 1");
            App.clear(phone);
        }
    }
}
