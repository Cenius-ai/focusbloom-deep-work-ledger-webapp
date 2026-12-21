# Using Focusbloom

A short walkthrough of everything the app ships with. Sign in with the demo
account (`cenius@cenius.ai` / `cenius`) or create your own; every screen below
is reachable from the top navigation.

## 1. Start a focus block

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

## 2. Breaks

- A 25/5 block earns a **5 minute** short break, a 50/10 block a **10 minute**
  one.
- Every **fourth** completed block *of the day* earns a **20 minute long
  break**. The rule is evaluated from stored completions, so it cannot drift.
- Press **End break** to return to idle and start the next block. Reloading
  during a break restores the break and its remaining time.

## 3. Projects

`/projects` is the project manager:

- **New project** — name plus one of six palette colours.
- **Edit** — opens a right-hand slide-over with the name, colour and an
  archive checkbox.
- **Archive** — hides the project from the start selector but keeps it visible
  on historical blocks.
- **Delete** — asks first, then removes the project; its blocks stay in the
  ledger as **Unassigned** with their focused minutes untouched.

## 4. Ledger

`/sessions` lists your blocks newest first: date, project, cycle, focused
minutes, interruptions and status. Use the filter rail to narrow by project
and/or date range; **Clear filters** resets it. Every row opens the block's
detail page with its time accounting (planned / focused / paused).

## 5. Weekly chart

The dashboard chart covers the last seven days of *completed* focus time. The
total above it is the sum of the bars, the peak day is named underneath, and the
project select filters the chart (and the "This week" summary on the rail is
always the unfiltered total). A week without completed blocks shows a friendly
empty state instead of an empty chart.

## 6. Account

- Sign out from the top-right control; the server deletes the session row so the
  cookie is dead immediately.
- Sessions expire after 14 days.
- Passwords are hashed with PBKDF2-HMAC-SHA256 (120k iterations, per-password
  salt); session tokens are stored only as SHA-256 digests.

## Keyboard and accessibility notes

- Every control is a real button, link, input or native select/radio.
- `Tab` reaches the skip link, the navigation, then the page content; focus
  rings are visible on every interactive element.
- Forms validate on submit and put the message at the field with
  `aria-invalid="true"`; `Enter` submits.
- Tables turn into label/value cards below 640px; nothing scrolls sideways at
  320 or 390px.
