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
import java.util.Arrays;
import java.util.HashMap;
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
            SystemClock.sleep(800);
            List<long[]> shown = new ArrayList<>();
            for (String line : phone.executeShellCommand("dumpsys SurfaceFlinger --latency " + layer).split("\n")) {
                String[] w = line.trim().split("\\s+");
                if (w.length == 3) shown.add(new long[] {Long.parseLong(w[0]), Long.parseLong(w[1])});
            }
            frames.put(tapped, shown);
        }
        SystemClock.sleep(500);
        List<Double> total = new ArrayList<>(), ready = new ArrayList<>(), wait = new ArrayList<>(), brain = new ArrayList<>(), host = new ArrayList<>(), frame = new ArrayList<>(), show = new ArrayList<>();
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
            wait.add((double) from - up); brain.add((double) to - from); host.add((double) drawn - to); frame.add((double) ended - drawn); ready.add((double) ended - up);
            // The last frame handed over before this one's work ended is this one.
            long at = 0;
            for (long[] f : frames.getOrDefault(Integer.parseInt(w[1]), new ArrayList<>())) if (f[0] <= ended + 1_000_000 && f[0] > to && f[1] > to && f[1] < Long.MAX_VALUE) at = f[1];
            if (at > 0) { total.add((double) at - up); show.add((double) at - ended); }
        }
        say(name + ": " + count + " taps, " + answered + " answered, " + during + " of them mid-save, " + total.size() + " seen on the screen");
        say("  " + name + ": finger up to shown on the screen: " + spread(total));
        say("  " + name + ": finger up to the frame being ready: " + spread(ready));
        say("  " + name + ": of that, before the brain: " + spread(wait));
        say("  " + name + ": of that, the brain: " + spread(brain));
        say("  " + name + ": of that, from its answer to the page being drawn: " + spread(host));
        say("  " + name + ": of that, finishing the frame: " + spread(frame));
        say("  " + name + ": then until the screen showed it: " + spread(show));
        assertTrue(name + ": only " + answered + " of " + count + " taps were answered", answered >= count * 9 / 10);
        if (saving) assertTrue(name + ": only " + during + " taps landed mid-save", during >= count * 8 / 10);
    }

    private void press(String label) throws Exception {
        phone.executeShellCommand("logcat -c");
        tap(button(label));
        SystemClock.sleep(6_000);
        // What the brain spent on each kind of message since the last press here.
        for (String line : phone.executeShellCommand("logcat -d -s -v raw TAP").split("\n")) {
            String[] w = line.trim().split(" ");
            int n = w.length;
            if (line.startsWith("problem")) say(line);
            if (w[0].equals("brain")) say("  up to " + label + ", the brain on " + String.join(" ", Arrays.copyOfRange(w, 1, n - 3)) + ": " + w[n - 3] + " times, median " + ms(Double.parseDouble(w[n - 2])) + " ms, worst " + ms(Double.parseDouble(w[n - 1])) + " ms");
        }
    }

    @Test
    public void aTapReachesTheScreen() throws Exception {
        say(Build.MODEL + ", Android " + Build.VERSION.RELEASE + ", " + Build.SUPPORTED_ABIS[0]);
        // As the phone itself does with an app that's been used for a while.
        say("made ready: " + phone.executeShellCommand("cmd package compile -m speed -f " + APP).trim());
        phone.executeShellCommand("am start -W -n " + APP + "/.TapActivity");
        button("React");
        SystemClock.sleep(3_000);
        List<Point> places = new ArrayList<>();
        for (UiObject2 b : phone.findObjects(By.text("React"))) places.add(b.getVisibleCenter());
        // One at the very edge could be under the system's own bar.
        if (places.size() > 1) places.remove(places.size() - 1);
        for (String line : phone.executeShellCommand("dumpsys SurfaceFlinger --list").split("\n")) if (line.contains(APP + "/")) { say("layer " + line.trim()); layer = line.trim(); }
        phase("first taps", places, 5, false);
        phase("no save", places, 30, false);
        press("Save");
        phase("saving a log of 1500", places, 40, true);
        press("Rest");
        press("Save full");
        phase("saving a full log", places, 40, true);
        press("Rest");
    }
}
