# Poopalz agent notes

- **What it is:** the [README](README.md), and each folder's own: [api](api/README.md), [sites](sites/README.md).
- **Pull requests:** follow ourostack's [every PR merges fast](https://github.com/ourostack/.github/blob/main/agents/prs-merge-within-30-minutes.md) and publish with `gh ouro-pr`.
- **The server's half goes first, in its own pull request.** A change to only `api/` or `sites/` needs no Mac, so it's live in minutes. With one line of the app in it, it waits an hour or two for the app's tests. The app reaches people hours later still, and older builds keep calling the server, so the server's half has to work with the app that's already out. When a feature needs both, open the server's pull request as soon as it's ready, then the app's. If it can't go out alone (it would break an older build, or a page would promise what the app can't do yet), that's worth fixing before either merges, or the page waits for the build.
- **A script or workflow the phones don't read needs no Mac either.** [`untested.py`](.github/scripts/testflight/untested.py) names the ones they do read.
- **Is it live?** `https://api.poopalz.com/health`, `https://poopalz.com/version.txt`, `https://poopalz.org/version.txt` and `https://app.poopalz.com/version.txt` name the commit people are getting.
- **[Interfaces follow Ouro UI](https://github.com/ourostack/.github/blob/main/agents/interfaces-follow-ouro-ui.md)**, and **[privacy notices and terms](https://github.com/ourostack/.github/blob/main/agents/privacy-and-terms.md)** before you change what we say about people's data.

<!-- ouro-ui:bar -->
**The bar, for people and agents alike** ([design craft](https://ui.ouroboros.bot/docs/design-craft/#the-bar)): would the people who made the Mac and the iPhone ship it? Whenever you scope or design something a person or an agent meets (a screen, a menu, a setting, a command, an action, a tool, a line of output):

1. Start from the jobs people do, in their words. Read a reference product's items, a service's functions or an API's fields as evidence of jobs, never as the list to build.
2. Make the first cut restraint: for each thing, name the job it serves and ask what breaks if it goes; if nothing does, leave it out and say why. Give each job one way in, not one per item or function, and extend the one that exists before adding another.
3. Build what is left well, the basics people use daily among it, for the person and for agents, with a result that says what it did.
4. Write how fresh people or fresh agents doing a real job will prove it, and rerun them after each small change.
5. Before you show a scope or design, follow the [`the-bar` skill](.agents/skills/the-bar/SKILL.md): a fresh agent that didn't write it checks every item against these steps, and you fix what it finds.
6. Never write a page's own layout: start from [Ouro UI's start](https://ui.ouroboros.bot/docs/installing/#start-a-new-app), whose page brings its column, margins and type, and give it your brand through tokens. Before you open a pull request, run [Ouro check](https://ui.ouroboros.bot/docs/guardrails/#the-screen-check) on every page you touched, at a phone's sizes first, and fix what it finds instead of waiving it.

**Asked to create a new app, site or service, separate from this repository's own?** Open [what a new app starts with](https://github.com/ourostack/.github/blob/main/agents/new-app-stack.md) before you answer. In your first reply, name the choices it lists and say which of them, if any, it marks as still open, even if you also have to ask what the app does or where it goes; leave out only the parts you know it won't have. A new app doesn't take this repository's stack by default. Running, changing or splitting up what is already here isn't a new app.
<!-- /ouro-ui:bar -->
