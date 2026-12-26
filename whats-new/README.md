# What's new, for testers

TestFlight shows these notes with each build. A pull request that changes the app adds one here, and the build puts together the ones added since the build before. Nobody writes notes at release time.

Name the file after the change, such as `draw-your-own.md`, and write one line in it: what's new, then where to find it.

```
Draw your own poo and throw it about. After a drop, tap the smiley beside Flush, then the pencil.
```

- Write it for somebody who only uses the app. No version numbers, pull request numbers or words about our own tools.
- Say only what this build does, and use the words on the screen.
- Keep it to 200 characters. TestFlight shows Markdown and links as typed, so leave them out.
- Name a button in words. App Store Connect takes emoji out, which can leave a hole in the sentence.
- If nobody using the app could notice the change, the whole note is `Nothing to see.`

CI checks this (`.github/scripts/testflight/notes.py`). Changes to only tests, the server, the sites or a package's version need no note.
