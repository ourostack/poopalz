# Poopalz agent notes

- **What it is:** the [README](README.md), and each folder's own: [api](api/README.md), [sites](sites/README.md).
- **Pull requests:** follow ourostack's [every PR merges fast](https://github.com/ourostack/.github/blob/main/agents/prs-merge-within-30-minutes.md) and publish with `gh ouro-pr`.
- **The server's half goes first, in its own pull request.** A change to only `api/` or `sites/` needs no Mac, so it's live in minutes. With one line of the app in it, it waits an hour or two for the app's tests. The app reaches people hours later still, and older builds keep calling the server, so the server's half has to work with the app that's already out. When a feature needs both, open the server's pull request as soon as it's ready, then the app's. If it can't go out alone (it would break an older build, or a page would promise what the app can't do yet), that's worth fixing before either merges, or the page waits for the build.
- **A script or workflow the phones don't read needs no Mac either.** [`untested.py`](.github/scripts/testflight/untested.py) names the ones they do read.
- **Is it live?** `https://api.poopalz.com/health`, `https://poopalz.com/version.txt` and `https://poopalz.org/version.txt` name the commit people are getting.
- **[Interfaces follow Ouro UI](https://github.com/ourostack/.github/blob/main/agents/interfaces-follow-ouro-ui.md)**, and **[privacy notices and terms](https://github.com/ourostack/.github/blob/main/agents/privacy-and-terms.md)** before you change what we say about people's data.
