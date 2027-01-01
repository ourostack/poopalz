package com.poopalz.pages.test;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.TextView;
import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.util.stream.Collectors;

/** Stands in for somebody's spreadsheet app: it shows the file it's given. */
public class SpreadsheetActivity extends Activity {
    @Override
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        TextView words = new TextView(this);
        words.setPadding(48, 240, 48, 48);
        Uri file = getIntent().getParcelableExtra(Intent.EXTRA_STREAM);
        try (InputStream in = getContentResolver().openInputStream(file)) {
            words.setText(new BufferedReader(new InputStreamReader(in)).lines().collect(Collectors.joining("\n")));
        } catch (Exception problem) {
            words.setText("Couldn't read it: " + problem);
        }
        setContentView(words);
    }
}
