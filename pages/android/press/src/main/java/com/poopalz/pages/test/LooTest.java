package com.poopalz.pages.test;

import static org.junit.Assert.assertTrue;

import android.graphics.Rect;
import android.view.accessibility.AccessibilityNodeInfo;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class LooTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    private void see(String words) {
        assertTrue("never saw " + words, phone.wait(Until.hasObject(By.text(words)), 30_000));
    }

    /** The whole row in one line. */
    private void seeFaces(String line) {
        assertTrue("never saw " + line, phone.wait(Until.hasObject(By.desc(line)), 30_000));
    }

    /** Drags by the page's edge, where nothing is that takes the finger. */
    private void press(String label) {
        int edge = phone.getDisplayWidth() / 40, high = phone.getDisplayHeight() * 2 / 5, low = phone.getDisplayHeight() * 3 / 5;
        for (int tries = 0; tries < 6 && !phone.hasObject(By.text(label)); tries++) phone.swipe(edge, low, edge, high, 20);
        Press.on(phone, By.text(label), () -> see(label));
    }

    /** What TalkBack gets, which UiAutomator's own objects leave half of out. */
    private AccessibilityNodeInfo throwing(AccessibilityNodeInfo in) {
        if (in == null || "Chuck one".contentEquals(in.getContentDescription() == null ? "" : in.getContentDescription())) return in;
        for (int i = 0; i < in.getChildCount(); i++) {
            AccessibilityNodeInfo found = throwing(in.getChild(i));
            if (found != null) return found;
        }
        return null;
    }

    private AccessibilityNodeInfo throwing() {
        return throwing(InstrumentationRegistry.getInstrumentation().getUiAutomation().getRootInActiveWindow());
    }

    private void holds(String value) throws Exception {
        String last = "";
        for (int tries = 0; tries < 100; tries++) {
            AccessibilityNodeInfo node = throwing();
            last = node == null ? "nothing" : String.valueOf(node.getStateDescription());
            if (last.equals(value)) return;
            Thread.sleep(200);
        }
        assertTrue(last + " isn't " + value, false);
    }

    private void getOneIn() {
        AccessibilityNodeInfo node = throwing();
        for (AccessibilityNodeInfo.AccessibilityAction action : node.getActionList()) {
            if ("Get one in the loo".contentEquals(action.getLabel() == null ? "" : action.getLabel())) node.performAction(action.getId());
        }
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/loo-" + name + ".png");
    }

    @Test
    public void theLooSaysWhosHereUntilYouFlush() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/loo com.poopalz.pages");
            see("Maya and 2 others are in here with you");
            see("3 pooping, 1 watching");
            seeFaces("Here: you, Maya, having a coffee one, Felix, Priya, phone away, and Maya's pal");
            holds("9 on the screen");
            Thread.sleep(3000);
            // High up, where nothing lies that it could grab.
            Rect room = new Rect();
            throwing().getBoundsInScreen(room);
            phone.click(room.left + room.width() / 3, room.top + room.height() / 20);
            holds("10 on the screen");
            getOneIn();
            holds("10 on the screen, 1 in the loo");
            picture(look);
            press("Flush 🚽");
            // It says so for a moment, and closes by itself.
            see("To all 2 pals");
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/loo?people=12 com.poopalz.pages");
            seeFaces("Here: you, Maya, having a coffee one, Felix, Priya, phone away, 4 of Felix's pals, Maya's pal, and 3 others");
            picture(look + "-crowd");
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
