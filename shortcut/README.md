# The ready-made "pooping?" shortcut

Somebody opens an app they scroll, and the shortcut asks Poopalz whether to ask "pooping?". Poopalz decides (`PoopingAsk` in PoopalzCore) and shows the question itself, so changing when it asks never needs a new shortcut.

`make.py` is the source: Poopalz's action, the apps that start ticked, and the question that puts the Automation switch on the Add screen. The app opens the copy at `Links.poopingShortcut` in `Poopalz/Features/Me/MeView.swift`.

**A change here reaches only people who add the shortcut afterwards.** Everybody else keeps the copy they added, so never rename `AskPoopingIntent`.

## Make the link again

You need a Mac on macOS 27, signed in to iCloud with the account that should own the link. The account's owner can take the link away later, so don't use a personal one.

1. Run `python3 shortcut/make.py /tmp/pooping`. It writes and signs `/tmp/pooping/pooping?.shortcut`.
2. Open that file and choose Add Shortcut.
3. In Shortcuts, select "pooping?", then choose Share, Copy iCloud Link and Share.
4. Check what the link gives people. The last part of the link is its id:

   ```sh
   curl -s https://www.icloud.com/shortcuts/api/records/<id>
   ```

   Download `fields.shortcut.value.downloadURL` and read it with `plutil -p`. It should have the action, every app under `WFSelectedApps`, and one entry in `WFWorkflowImportQuestions`. The public page shows the shortcut's name and "Shared with iCloud", and no name for whoever shared it.
5. Put the link in `Links.poopingShortcut`, and try the whole set-up on iOS 27: the switch, Add Shortcut, then Run it once.

Leave "pooping?" in that Mac's Shortcuts library. Whether the link outlives it hasn't been tried.
