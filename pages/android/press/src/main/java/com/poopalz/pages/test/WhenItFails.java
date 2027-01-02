package com.poopalz.pages.test;

import android.util.Log;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.UiDevice;
import java.io.File;
import org.junit.runner.notification.Failure;
import org.junit.runner.notification.RunListener;

/** Keeps the screen as it was when a press failed, and what Android knew about each part of it, before the next press changes it. */
public class WhenItFails extends RunListener {
    @Override
    public void testFailure(Failure failure) {
        try {
            UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());
            String name = "failed-" + failure.getDescription().getTestClass().getSimpleName() + "-" + failure.getDescription().getMethodName();
            phone.executeShellCommand("screencap -p /sdcard/" + name + ".png");
            File parts = new File(InstrumentationRegistry.getInstrumentation().getContext().getExternalFilesDir(null), name + ".xml");
            phone.dumpWindowHierarchy(parts);
            phone.executeShellCommand("cp " + parts + " /sdcard/" + name + ".xml");
        } catch (Exception error) {
            Log.w("WhenItFails", "couldn't keep the screen", error);
        }
    }
}
