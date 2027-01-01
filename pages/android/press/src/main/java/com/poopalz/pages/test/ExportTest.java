package com.poopalz.pages.test;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public class ExportTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());

    private void see(String words) {
        assertTrue("never saw " + words, phone.wait(Until.hasObject(By.text(words)), 30_000));
    }

    private void press(String label) {
        see(label);
        phone.findObject(By.text(label)).click();
    }

    private void picture(String name) throws Exception {
        phone.waitForIdle();
        Thread.sleep(700);
        phone.executeShellCommand("screencap -p /sdcard/export-" + name + ".png");
    }

    @Test
    public void itSharesBothFiles() throws Exception {
        for (String look : new String[] {"light", "dark"}) {
            phone.executeShellCommand("cmd uimode night " + (look.equals("dark") ? "yes" : "no"));
            phone.executeShellCommand("am start -W -a android.intent.action.VIEW -d poopalz-pages://open/export com.poopalz.pages");
            see("For your doctor");
            see("7 drops, with any Bristol types and things you noticed. Made on this device; you choose where it goes.");
            picture(look);
            for (String[] file : new String[][] {{"Share PDF", "pdf"}, {"Share spreadsheet (CSV)", "csv"}}) {
                press(file[0]);
                // Android's own share sheet, which names the file.
                BySelector offered = By.textContains("Poopalz gut log." + file[1]);
                boolean isOffered = phone.wait(Until.hasObject(offered), 30_000);
                picture(look + "-" + file[1]);
                assertTrue("never offered the " + file[1], isOffered);
                if (file[1].equals("csv")) {
                    // Another app can read what it's given.
                    press("Test sheets");
                    assertTrue("the other app couldn't read it", phone.wait(Until.hasObject(By.textContains("date,time,kind,bristol_type")), 30_000));
                }
                phone.pressBack();
                // The page shows behind the sheet, so only this says that it's closed and the next press reaches the page.
                assertTrue("the share sheet stayed", phone.wait(Until.gone(offered), 30_000));
                see("For your doctor");
                assertFalse("it said the " + file[1] + " failed", phone.hasObject(By.text("That didn’t work. Try again.")));
            }
            press("Back");
            assertTrue("Back stayed on the page", phone.wait(Until.gone(By.text("For your doctor")), 30_000));
            // The app counts a start soon after the last as a bad one, and won't open after two, so the next is a new install.
            phone.executeShellCommand("pm clear com.poopalz.pages");
        }
    }
}
