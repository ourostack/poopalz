package com.poopalz.speed.test;

import static org.junit.Assert.assertTrue;

import android.app.Instrumentation;
import android.graphics.Point;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.util.Log;
import android.view.InputDevice;
import android.view.MotionEvent;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.UiObject2;
import androidx.test.uiautomator.Until;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import org.junit.Test;
import org.junit.runner.RunWith;

/**
 * Taps React at random moments, with no save on and then with saves running one after another, and says how long it was from
 * the finger lifting to the screen showing the answer. When a frame was shown comes from Android's own screen service.
 */
@RunWith(AndroidJUnit4.class)
public class TapTest {
    private static final String APP = "com.poopalz.speed";
    private final Instrumentation in = InstrumentationRegistry.getInstrumentation();
    private final UiDevice phone = UiDevice.getInstance(in);
    private final Random dice = new Random(7);
    /** In order: the app has the touch, the press is known, the host takes it, has checked it, the brain's thread is free for it, the brain is asked, it answers, its text is read, unchanged parts are found, it's checked, it's on the main thread, its nodes are made, it's composed, it's drawn, the frame is ready. */
    private static final String[] STAGES = {"delivered", "pressed", "taken", "sent", "turn", "asked", "brain", "read", "shared", "checked", "composing", "nodes", "composed", "drawn", "ready"};
    private String layer = "";
    private int tapped = 0;

    private void say(String line) {
        Log.i("PHONE", line);
        Bundle b = new Bundle();
        b.putString("stream", "\nPHONE " + line);
        in.sendStatus(2, b);
    }

    private void finger(int action, long down, long at, Point p) {
        MotionEvent e = MotionEvent.obtain(down, at, action, p.x, p.y, 0);
        e.setSource(InputDevice.SOURCE_TOUCHSCREEN);
        in.getUiAutomation().injectInputEvent(e, true);
        e.recycle();
    }

    private void tap(Point p) {
        long down = SystemClock.uptimeMillis();
        finger(MotionEvent.ACTION_DOWN, down, down, p);
        SystemClock.sleep(60);
        finger(MotionEvent.ACTION_UP, down, SystemClock.uptimeMillis(), p);
    }

    private Point button(String label) {
        UiObject2 b = phone.wait(Until.findObject(By.text(label)), 30_000);
        assertTrue("no " + label + " button", b != null);
        return b.getVisibleCenter();
    }

    private static String ms(double ns) { return String.valueOf(Math.round(ns / 1e4) / 100.0); }

    private static String spread(List<Double> all) {
        double[] a = all.stream().mapToDouble(d -> d).sorted().toArray();
        int n = a.length;
        if (n == 0) return "none";
        return "median " + ms(a[n / 2]) + " ms, slowest 1 in 20 " + ms(a[(n * 19 + 19) / 20 - 1]) + " ms, worst " + ms(a[n - 1]) + " ms";
    }

    private void phase(String name, List<Point> places, int count, boolean saving) throws Exception {
        phone.executeShellCommand("logcat -c");
        Map<Integer, List<long[]>> frames = new HashMap<>();
        for (int i = 0; i < count; i++) {
            SystemClock.sleep(300 + dice.nextInt(400));
            tap(places.get(i % places.size()));
            tapped++;
            SystemClock.sleep(600);
            List<long[]> shown = new ArrayList<>();
            for (String line : phone.executeShellCommand("dumpsys SurfaceFlinger --latency " + layer).split("\n")) {
                String[] w = line.trim().split("\\s+");
                if (w.length == 3) shown.add(new long[] {Long.parseLong(w[0]), Long.parseLong(w[1])});
            }
            frames.put(tapped, shown);
        }
        SystemClock.sleep(500);
        List<Double> total = new ArrayList<>(), ready = new ArrayList<>(), show = new ArrayList<>();
        // Each stage's share is the time since the one before it.
        Map<String, List<Double>> stages = new LinkedHashMap<>();
        for (String s : STAGES) stages.put(s, new ArrayList<>());
        List<Double> swift = new ArrayList<>(), text = new ArrayList<>();
        int during = 0, answered = 0;
        for (String line : phone.executeShellCommand("logcat -d -s -v raw TAP").split("\n")) {
            if (line.startsWith("problem")) say(line);
            if (!line.startsWith("tap ")) continue;
            String[] w = line.trim().split(" ");
            long up = Long.parseLong(w[2]), from = Long.parseLong(w[3]), to = Long.parseLong(w[4]), drawn = Long.parseLong(w[5]), ended = Long.parseLong(w[6]);
            boolean mid = w[7].equals("1");
            answered++;
            if (mid) during++;
            if (saving && !mid) continue;
            ready.add((double) ended - up);
            Map<String, Long> at0 = new HashMap<>();
            for (int k = 8; k < w.length; k++) at0.put(w[k].split("=")[0], Long.parseLong(w[k].split("=")[1]));
            if (at0.containsKey("behind-swift")) { swift.add((double) at0.get("behind-swift")); text.add((double) at0.get("behind-text")); }
            at0.put("asked", from); at0.put("brain", to); at0.put("drawn", drawn); at0.put("ready", ended);
            long last = up;
            for (String s : STAGES) if (at0.containsKey(s)) { stages.get(s).add((double) at0.get(s) - last); last = at0.get(s); }
            // The last frame handed over before this one's work ended is this one.
            long at = 0;
            for (long[] f : frames.getOrDefault(Integer.parseInt(w[1]), new ArrayList<>())) if (f[0] <= ended + 1_000_000 && f[0] > to && f[1] > to && f[1] < Long.MAX_VALUE) at = f[1];
            if (at > 0) { total.add((double) at - up); show.add((double) at - ended); }
        }
        say(name + ": " + count + " taps, " + answered + " answered, " + during + " of them mid-save, " + total.size() + " seen on the screen");
        say("  " + name + ": finger up to shown on the screen: " + spread(total));
        say("  " + name + ": finger up to the frame being ready: " + spread(ready));
        for (String s : STAGES) if (!stages.get(s).isEmpty()) say("  " + name + ": of that, " + s + ": " + spread(stages.get(s)));
        if (!swift.isEmpty()) say("  " + name + ": in the wait for the brain's thread, Swift worked " + spread(swift));
        if (!text.isEmpty()) say("  " + name + ": in that wait, the host worked on text and bytes " + spread(text));
        say("  " + name + ": then until the screen showed it: " + spread(show));
        assertTrue(name + ": only " + answered + " of " + count + " taps were answered", answered >= count * 9 / 10);
        if (saving) assertTrue(name + ": only " + during + " taps landed mid-save", during >= count * 8 / 10);
    }

    private void press(String label) throws Exception {
        phone.executeShellCommand("logcat -c");
        tap(button(label));
        SystemClock.sleep(4_000);
        // What the brain spent on each kind of message since the last press here.
        for (String line : phone.executeShellCommand("logcat -d -s -v raw TAP").split("\n")) {
            String[] w = line.trim().split("\\|");
            if (line.startsWith("problem")) say(line);
            if (w[0].startsWith("brain ")) say("  up to " + label + ", the " + w[0] + ": " + w[1] + " times, " + w[2] + " over 16 ms; median, slowest 1 in 20 or worst: " + ms(Double.parseDouble(w[3])) + " ms, " + ms(Double.parseDouble(w[4])) + " of it working, at " + w[5] + " MHz");
        }
    }

    @Test
    public void aTapReachesTheScreen() throws Exception {
        say(Build.MODEL + ", Android " + Build.VERSION.RELEASE + ", " + Build.SUPPORTED_ABIS[0]);
        // As the phone itself does with an app that's been used for a while.
        say("Ouro UI for Android 0.20.1; the kit fix is ouro-ui-android#195 at 03ee446");
        say("made ready: " + phone.executeShellCommand("cmd package compile -m speed -f " + APP).trim());
        // The new way goes first: the phone may be cooler, or its app newer, on the first than on the last.
        way("new", "--ez on true --ez layers true", Saves.BOTH);
        // Only the bytes differ, so this says what they give a tap.
        way("new with base64", "--ez on true --ez layers true --ez base64 true", Saves.FULL);
        // ouro-ui-android#195, which still has base64, so the way before this one is the one to hold it against.
        way("the kit fix", "--ez fix true --ez layers true", Saves.FULL);
        way("new without layers", "--ez on true", Saves.NONE);
        way("as it is", "--ez on false", Saves.FULL);
        way("as it is with layers", "--ez on false --ez layers true", Saves.NONE);
        way("by hand", "--ez hand true", Saves.NONE);
    }

    private enum Saves { NONE, FULL, BOTH }

    private void way(String name, String how, Saves saves) throws Exception {
        phone.executeShellCommand("am force-stop " + APP);
        SystemClock.sleep(1_000);
        tapped = 0;
        phone.executeShellCommand("am start -W -n " + APP + "/.TapActivity " + how);
        button("React");
        SystemClock.sleep(3_000);
        List<Point> places = new ArrayList<>();
        for (UiObject2 b : phone.findObjects(By.text("React"))) places.add(b.getVisibleCenter());
        // One at the very edge could be under the system's own bar.
        if (places.size() > 1) places.remove(places.size() - 1);
        for (String line : phone.executeShellCommand("dumpsys SurfaceFlinger --list").split("\n")) if (line.contains(APP + "/")) layer = line.trim();
        phase(name + ", no save", places, 25, false);
        if (saves == Saves.NONE) return;
        if (saves == Saves.BOTH) {
            press("Save");
            phase(name + ", saving", places, 40, true);
            press("Rest");
        }
        press("Save full");
        phase(name + ", saving a full log", places, 25, true);
        press("Rest");
    }
}
