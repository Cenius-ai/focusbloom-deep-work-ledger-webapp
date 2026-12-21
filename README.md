# Focusbloom Deep Work Ledger — complete Full-stack app monitoring dashboard example app

If you want a self-hosted monitoring dashboard without the vendor lock-in, **Focusbloom Deep Work Ledger** is ready to run. Built with Full-stack app and Apache-2.0-licensed, Focusbloom Deep Work Ledger ships complete — one clone, one install command. Focusbloom is a self-hosted deep-work ledger built on Nim + Jester with SQLite persistence: you sign up, tag your work with projects, run 25/5 or 50/10 focus cycles (with a long break every four cycles), log interrupt…. [Open Focusbloom Deep Work Ledger on cenius.ai](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp) to customise it without touching a line of Focusbloom Deep Work Ledger code.


[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE) ![Stack](https://img.shields.io/badge/Stack-Full--stack%20app-3b82f6) [![Built with cenius.ai](https://img.shields.io/badge/Built%20with-cenius.ai-8b5cf6)](https://cenius.ai)

[![Open in cenius.ai](https://img.shields.io/badge/▶%20Open%20%26%20edit%20in-cenius.ai-8b5cf6?style=for-the-badge)](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp)

> **▶ [Open & edit in cenius.ai](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp)** — one click to an editable workspace: describe changes in plain English, get an instant preview, one-click deploy and host. Modifications made on the platform come with full rebrand & relicense rights.

_Local clone? See [Quick start](#quick-start) below. cenius.ai is the zero-setup path._

## Demo

![Focusbloom Deep Work Ledger — monitoring dashboard](.github/media/poster.png)

![Focusbloom Deep Work Ledger demo — monitoring dashboard built with Full-stack app](.github/media/hero_flagship.gif)

▶ **[See it in action](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp)** — full demo on the project page · [MP4](.github/media/demo.mp4)

## Screenshots

<img src=".github/media/shot-1.png" width="32%" alt="Focusbloom Deep Work Ledger monitoring dashboard screenshot 1"/> <img src=".github/media/shot-2.png" width="32%" alt="Focusbloom Deep Work Ledger monitoring dashboard screenshot 2"/> <img src=".github/media/shot-3.png" width="32%" alt="Focusbloom Deep Work Ledger monitoring dashboard screenshot 3"/>

## Architecture

No external services required: the entire monitoring dashboard runs from this Full-stack app repo (47 files). Top-level layout: `migrations/`, `public/`, `scripts/`, `src/`, `tests/`. `install.sh` provisions dependencies and seeds demo data so the app starts with something real to explore. Full setup details: [`INSTALL.md`](INSTALL.md).

## Features

- Account auth (sign up, sign in, sign out)
- Projects as session tags
- Focus cycles: 25/5 and 50/10 with long breaks
- Session recording
- Interruption counter per session
- Weekly deep-work hours chart
- Session ledger (list, filter, edit, delete)
- Demo seed data and open-source packaging

## Quick start

```bash
./install.sh   # installs dependencies + seeds demo data
```

See [`INSTALL.md`](INSTALL.md) for full setup and usage instructions.

## Usage guide

A short walkthrough of everything the app ships with. Sign in with the demo
account (`cenius@cenius.ai` / `cenius`) or create your own; every screen below
is reachable from the top navigation.

### 1. Start a focus block

1. Open `/dashboard`.
2. Pick a cycle: **25 / 5** (25 minutes of focus, 5 minute break) or
   **50 / 10** (50 minutes, 10 minute break).
3. Optionally choose a project and type a note for the block.
4. Press **Start focus block**. The countdown is server-owned: reload the page
   or close the tab and the remaining time is exactly what it should be.

While a block runs you can:

- **Pause** — the clock freezes and paused time never counts as focus time;
  **Resume** continues from the stored remaining time.
- **Log interruption** — one click, one atomically incremented counter on the
  stored session. The number on the timer is the database value, and it is the
  same number the ledger shows afterwards.
- **Complete block** — ends the block, stores the focused seconds (pause
  excluded), and starts the break that the cycle earns.

When the countdown reaches zero the browser tells the server the block is over
and the break starts automatically, so leaving the page open is enough.

### 2. Breaks

_Full guide: [`USAGE.md`](USAGE.md)_

## FAQ

### What's the quickest way to self-host Focusbloom Deep Work Ledger?

`git clone` + `./install.sh` gets you a running instance — the install script provisions dependencies and demo data. Full steps live in [`INSTALL.md`](INSTALL.md); nothing external is needed to try it.

### Is there a no-code way to modify Focusbloom Deep Work Ledger?

[cenius.ai](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp) handles the implementation. Tell it what you want in everyday words, pick up the updated build. No coding needed.

### How do I make Focusbloom Deep Work Ledger my own brand?

Yes — and the easiest way is [remixing it on cenius.ai](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp): modifications made on the platform come with full rebrand and relicense rights over your derivative.

### What powers Focusbloom Deep Work Ledger under the hood?

Focusbloom Deep Work Ledger runs on Full-stack app. This repo holds the full production source: you can inspect every part of it before deploying. Highlights include interruption counter per session.

### Can I use Focusbloom Deep Work Ledger in a commercial project?

Yes — it ships under the Apache-2.0 license, which permits commercial use, modification and redistribution. The full text is in [LICENSE](LICENSE).

## License & rebranding

Released under the [Apache License 2.0](LICENSE) (© 2026 Cenius AI) — free for personal and commercial use. The Cenius name/logo are trademarks (see NOTICE).

**Need a customized version?** [Remix this app on cenius.ai](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp) — modifications made on the platform come with **full rebrand & relicense rights** over your derivative.

## Built with cenius.ai

This entire application — code, design, seeded demo data — was generated on **[cenius.ai](https://cenius.ai)** from a plain-English description.

- 🚀 [Build your own app on cenius.ai](https://cenius.ai)
- 🎛️ [Remix Focusbloom Deep Work Ledger on the marketplace](https://cenius.ai/marketplace/p/focusbloom-deep-work-ledger?ref=gh&utm_campaign=focusbloom-deep-work-ledger-webapp) — open it in a workspace, prompt for changes, and ship your own version.

More open-source apps: [the Cenius-ai catalog](https://github.com/Cenius-ai) · [showcase index](https://github.com/Cenius-ai/showcase)
