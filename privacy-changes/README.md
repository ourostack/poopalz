# Do people need telling?

[Our privacy page](https://poopalz.org/privacy) promises to tell people in the app before some changes. [The health data page](https://poopalz.org/health-privacy) promises to ask them first about some. The last lines of each say which ones.

A pull request adds a note here when it changes the words on `/privacy` or `/health-privacy`, adds a table, a column or another place to keep things on the server, asks the phone for a new permission, or changes `PrivacyInfo.xcprivacy`. Read both promises, name the file after the change, such as `real-app-code.md`, and write one line in it:

- `Asked in the app: ` or `Told in the app: ` and where they see it. That has to reach them before the change does.
- `Nobody needs telling: ` and why neither promise covers it.

People should rarely need telling. When a change would need it, first look for a way to build it that doesn't.

New words on a page also need the day they go out at its top.

How we write these pages, here and in every other app: [privacy notices and terms](https://github.com/ourostack/.github/blob/main/agents/privacy-and-terms.md).

CI checks this (`.github/scripts/privacy/promise.py`).
