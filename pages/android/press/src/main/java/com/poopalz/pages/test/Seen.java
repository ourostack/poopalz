package com.poopalz.pages.test;

import androidx.test.uiautomator.By;
import androidx.test.uiautomator.BySelector;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.Until;

import java.util.regex.Pattern;

final class Seen {
    private Seen() {}

    /**
     * Whether it's on the screen without scrolling. The long wait is for the app to draw anything at all: once it has, what hasn't come in three seconds is
     * further up or down the page, and waiting for it there only makes every press of it slower.
     */
    static boolean here(UiDevice phone, BySelector what) {
        phone.wait(Until.hasObject(By.pkg("com.poopalz.pages").text(Pattern.compile("(?s).+"))), 30_000);
        return phone.wait(Until.hasObject(what), 3_000);
    }
}
