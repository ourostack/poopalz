# Drawing an idea in pencil

Somebody types an idea for Poopalz. This draws it in pencil on the app's real page, so they can see whether it was understood before anybody builds it.

A model reads the words and fills in a form: which page, which pencil marks, where, and one line saying what would happen. It has no tools. A program checks the form and does the drawing, so a stranger's words never reach anything that can act, and the page under the pencil is the app's own, never a model's copy of it.

![Six ideas drawn on Poopalz's pages: a ghost poo on the wheel, a crown by a pal's name, days since your last one, a bigger Send, a Snooze button, and the usual time of day](examples.jpg)

## Make one

```sh
npm ci
echo "a little crown on whoever has the longest streak" | node idea-drawing.mjs make <pages> <out>
```

`make` runs the Copilot CLI, which has to be signed in. `IDEA_MODEL` picks another model than `claude-opus-5.6`. If the form can't be used, the model gets one more go with what was wrong.

To use a model some other way, do it in two steps:

```sh
node idea-drawing.mjs ask <pages> < words > prompt    # give this to a model with no tools
node idea-drawing.mjs draw <pages> <out> < reply      # its reply, checked and drawn
```

`<pages>` is the folder of page pictures the Pages workflow saves:

```sh
gh run download <run> --name "<the Poopalz pages artifact>" --dir pages
```

It holds a `manifest.json`, a picture of each page and a list of what's on it.

## What comes out

`answer.json`, always:

| `answer` | When | What to show |
|---|---|---|
| `drawing` | You'd see it on a page | The picture and the line |
| `line` | You wouldn't see it, or it changes how the whole app looks | The line |
| `nothing` | Nobody could misread it, like a spelling mistake | Neither |
| `unclear` | It can't tell what they want | The line, which says what it couldn't tell |
| `refused` | It's nasty, shows private details or isn't about the app | The line |

A drawing also has `page`, `says` (what the pencil shows, for somebody who can't see it), `at` (the pencil's box on the page, in points), and two pictures: `screen.png`, the page with the pencil on it, and `alone.png`, only the pencil, on a clear background.

It exits with 1 and says why when the form can't be used.

## Why this way

Ten ideas were tried two ways, and agents who hadn't read the ideas said what they saw. The other way was an image model. It redraws the whole page: words were misspelt, things moved, and one drawing replaced something it should have kept. What each one took and what readers said is on [#324](https://github.com/ourostack/poopalz/issues/324).
