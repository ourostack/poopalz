package com.poopalz.pages.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import android.os.Bundle;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

/**
 * Crashes the app on purpose, and is the server its reports go to: build it with -PreportsTo=http://127.0.0.1:8639/v1/diagnostics.
 * The app won't open after two quick starts, so each test has two at most.
 */
@RunWith(AndroidJUnit4.class)
public class CrashTest {
    private final UiDevice phone = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());
    private final BlockingQueue<String> reports = new LinkedBlockingQueue<>();
    private ServerSocket server;

    @Before
    public void listen() throws Exception {
        App.clear(phone);
        server = new ServerSocket(8639, 5, InetAddress.getByName("127.0.0.1"));
        new Thread(() -> {
            while (true) {
                try (Socket caller = server.accept()) {
                    caller.setSoTimeout(10_000);
                    reports.add(request(caller.getInputStream()));
                    caller.getOutputStream().write("HTTP/1.1 202 Accepted\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".getBytes(StandardCharsets.US_ASCII));
                } catch (IOException over) {
                    if (server.isClosed()) return;
                }
            }
        }).start();
    }

    @After
    public void leaveNothingOpen() throws Exception {
        server.close();
        App.clear(phone);
    }

    /** What was asked for, a line of its own, and then what was sent with it. */
    private static String request(InputStream from) throws IOException {
        ByteArrayOutputStream all = new ByteArrayOutputStream();
        while (!all.toString("UTF-8").endsWith("\r\n\r\n")) all.write(next(from));
        String head = all.toString("UTF-8");
        int size = 0;
        for (String line : head.split("\r\n")) {
            if (line.toLowerCase(java.util.Locale.ROOT).startsWith("content-length:")) size = Integer.parseInt(line.substring(15).trim());
        }
        all.reset();
        while (all.size() < size) all.write(next(from));
        return head.split("\r\n")[0] + "\n" + all.toString("UTF-8");
    }

    private static int next(InputStream from) throws IOException {
        int next = from.read();
        if (next < 0) throw new IOException("it hung up");
        return next;
    }

    private void open() throws Exception {
        App.start(phone, "-a android.intent.action.VIEW -d poopalz-pages://open/settings com.poopalz.pages");
        assertTrue("Settings never opened", phone.wait(Until.hasObject(By.text("Settings")), 30_000));
    }

    /** Down the page until it's there. */
    private void see(String words) {
        int across = phone.getDisplayWidth() / 2, high = phone.getDisplayHeight() * 3 / 10, low = phone.getDisplayHeight() * 7 / 10;
        for (int tries = 0; tries < 12; tries++) {
            if (Seen.here(phone, By.text(words))) return;
            phone.swipe(across, low, across, high, 20);
        }
        throw new AssertionError("never saw " + words);
    }

    private void crash() throws Exception {
        String running = phone.executeShellCommand("pidof com.poopalz.pages").trim();
        assertTrue("it wasn't open", !running.isEmpty());
        phone.executeShellCommand("am crash com.poopalz.pages");
        for (int tries = 0; tries < 40; tries++) {
            if (!phone.executeShellCommand("pidof com.poopalz.pages").trim().equals(running)) return;
            Thread.sleep(500);
        }
        throw new AssertionError("it didn't crash");
    }

    @Test
    public void aCrashIsToldTheNextTimeItOpens() throws Exception {
        open();
        crash();
        assertNull("told before it opened again", reports.poll());
        open();
        String report = reports.poll(30, TimeUnit.SECONDS);
        assertNotNull("the crash was never told", report);
        // For the run's artifact, in said.txt.
        Bundle said = new Bundle();
        said.putString("stream", "\nThe report: " + report + "\n");
        InstrumentationRegistry.getInstrumentation().sendStatus(0, said);
        assertEquals("POST /v1/diagnostics HTTP/1.1", report.split("\n")[0]);
        for (String part : new String[] {"\"kind\":\"crash\"", "\"platform\":\"android\"", "\"exceptionType\":\"android.app.", "\"frames\":[{"}) {
            assertTrue("it lacks " + part + ": " + report, report.contains(part));
        }
        assertNull("told twice", reports.poll(3, TimeUnit.SECONDS));
    }

    @Test
    public void noCrashIsToldOnceReportsAreOff() throws Exception {
        open();
        Press.on(phone, By.text("Turn off reports"), () -> see("Turn off reports"));
        see("Turn on reports");
        // Saved, and not only shown.
        Thread.sleep(2_000);
        crash();
        open();
        see("Turn on reports");
        assertNull("told with reports off", reports.poll(10, TimeUnit.SECONDS));
    }
}
