package com.poopalz.speed;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import org.junit.Test;
import org.junit.runner.RunWith;

/** Runs the two programs on the phone and sends what they print back with the test's results, each line starting with PHONE. */
@RunWith(AndroidJUnit4.class)
public class SpeedTest {
    private static void say(String line) {
        Log.i("PHONE", line);
        Bundle b = new Bundle();
        b.putString("stream", "\nPHONE " + line);
        InstrumentationRegistry.getInstrumentation().sendStatus(2, b);
    }

    private String run(String program) throws Exception {
        String dir = InstrumentationRegistry.getInstrumentation().getTargetContext().getApplicationInfo().nativeLibraryDir;
        ProcessBuilder b = new ProcessBuilder(dir + "/lib" + program + ".so").redirectErrorStream(true);
        b.environment().put("LD_LIBRARY_PATH", dir);
        Process p = b.start();
        StringBuilder all = new StringBuilder();
        try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()))) {
            for (String line; (line = r.readLine()) != null; ) {
                say(line);
                all.append(line).append('\n');
            }
        }
        assertEquals(program + " stopped early: " + all, 0, p.waitFor());
        return all.toString();
    }

    @Test
    public void waitingCodeWorks() throws Exception {
        say(Build.MODEL + ", Android " + Build.VERSION.RELEASE + ", " + Build.SUPPORTED_ABIS[0]);
        String said = run("DoorTry");
        assertTrue(said, said.matches("(?s).*DOOR (\\d+) of \\1 right.*"));
    }

    @Test
    public void speed() throws Exception {
        assertTrue(run("Speed").contains("a loo of 120"));
    }
}
