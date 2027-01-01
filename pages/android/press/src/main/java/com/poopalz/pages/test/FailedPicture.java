package com.poopalz.pages.test;

import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.UiDevice;
import org.junit.runner.notification.Failure;
import org.junit.runner.notification.RunListener;

/** Keeps the screen as it was when a test failed, before the next one opens its page. */
public class FailedPicture extends RunListener {
    @Override
    public void testFailure(Failure failure) throws Exception {
        String test = failure.getDescription().getTestClass().getSimpleName().replace("Test", "").toLowerCase();
        UiDevice.getInstance(InstrumentationRegistry.getInstrumentation()).executeShellCommand("screencap -p /sdcard/failed-" + test + ".png");
    }
}
