## Shared HTML: document shells, the app chrome, and the small components used
## across the dashboard, ledger and project screens.
##
## Every value that originates from a user (names, notes, emails) goes through
## `esc` before it is concatenated into markup.

import std/[strutils, math]
import strformat
import models, timeutil

proc esc*(value: string): string =
  result = newStringOfCap(value.len + 16)
  for character in value:
    case character
    of '&': result.add "&amp;"
    of '<': result.add "&lt;"
    of '>': result.add "&gt;"
    of '"': result.add "&quot;"
    of '\'': result.add "&#39;"
    else: result.add character

proc f1(value: float): string =
  formatFloat(value, ffDecimal, 1)

proc glyph*(): string =
  """<span class="glyph" aria-hidden="true">&#8594;</span>"""

proc brandHtml*(href = "/dashboard"): string =
  &"""<a class="brand" href="{href}">
        <span class="brand-glyph" aria-hidden="true">&#9670;</span>
        <span class="brand-word">Focusbloom</span>
        <span class="brand-sub">Deep Work Ledger</span>
      </a>"""

proc headHtml*(title: string): string =
  &"""<meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>{esc(title)}</title>
      <link rel="icon" type="image/svg+xml" href="/favicon.svg">
      <link rel="stylesheet" href="/app.css">"""

proc publicLayout*(title, body: string, page = "public"): string =
  &"""<!DOCTYPE html>
<html lang="en">
<head>
{headHtml(title)}
</head>
<body class="public-page" data-page="{esc(page)}">
<a class="skip-link" href="#main">Skip to content</a>
<header class="topbar">
  <div class="topbar-inner">
    {brandHtml("/")}
    <nav class="mainnav" aria-label="Primary">
      <a href="/login">Sign in</a>
      <a class="btn btn-accent btn-sm" href="/signup">Create account</a>
    </nav>
  </div>
</header>
<main id="main" class="shell">
{body}
</main>
<footer class="site-foot">
  <p class="meta">Focusbloom Deep Work Ledger &middot; Nim + Jester &middot; SQLite ledger, no external services.</p>
</footer>
<script src="/app.js" defer></script>
</body>
</html>"""

proc appLayout*(user: User, active, title, body: string): string =
  var nav = ""
  for item in [("dashboard", "/dashboard", "Dashboard"),
               ("sessions", "/sessions", "Ledger"),
               ("projects", "/projects", "Projects")]:
    let current = if item[0] == active: """ aria-current="page"""" else: ""
    nav.add &"""<a href="{item[1]}"{current}>{item[2]}</a>"""
  &"""<!DOCTYPE html>
<html lang="en">
<head>
{headHtml(title)}
</head>
<body class="app-page" data-page="{esc(active)}">
<a class="skip-link" href="#main">Skip to content</a>
<header class="topbar">
  <div class="topbar-inner">
    {brandHtml("/dashboard")}
    <nav class="mainnav" aria-label="Primary">
      {nav}
    </nav>
    <div class="identity">
      <span class="identity-name">{esc(user.displayName)}</span>
      <span class="identity-email mono">{esc(user.email)}</span>
      <form method="post" action="/logout" class="inline-form">
        <button class="btn btn-quiet btn-sm" type="submit">Sign out</button>
      </form>
    </div>
  </div>
</header>
<main id="main" class="shell">
{body}
</main>
<div class="toast-stack" data-toast-stack aria-live="polite" aria-atomic="false"></div>
<script src="/app.js" defer></script>
</body>
</html>"""

proc pageHead*(title, subtitle: string, actions = ""): string =
  &"""<header class="page-head">
        <div class="page-head-copy">
          <h1>{title}</h1>
          <p class="meta">{subtitle}</p>
        </div>
        <div class="page-head-actions">{actions}</div>
      </header>"""

proc pill*(kind, text: string): string =
  &"""<span class="pill pill-{esc(kind)}">{esc(text)}</span>"""

proc phasePill*(phase: string): string =
  let kind =
    case phase
    of PhaseFocus: "focus"
    of PhaseShortBreak, PhaseLongBreak: "break"
    else: "idle"
  &"""<span class="pill pill-{kind}" data-phase-pill data-phase="{esc(phase)}">{esc(phaseLabel(phase))}</span>"""

proc dot*(color: string): string =
  let safe = if isValidColor(color): color else: "#5a6471"
  &"""<span class="dot" style="background:{safe}" aria-hidden="true"></span>"""

proc statusPill*(status: string): string =
  let kind =
    case status
    of StatusCompleted: "done"
    of StatusRunning: "focus"
    of StatusPaused: "paused"
    else: "idle"
  pill(kind, statusLabel(status))

proc emptyState*(title, hint: string, ctaHtml = ""): string =
  &"""<div class="empty-state">
        <p class="empty-title">{glyph()} {esc(title)}</p>
        <p class="meta">{esc(hint)}</p>
        {ctaHtml}
      </div>"""

proc formatAxis*(minutes: int): string =
  if minutes <= 0:
    return "0"
  f1(minutes.float / 60.0) & "h"

proc chartBarsHtml*(stats: WeeklyStats): string =
  ## CSS bars: the axis text stays at a readable size on a 390px viewport,
  ## which a scaled SVG could not guarantee.
  let maxMinutes = max(60, ((stats.maxMinutes + 29) div 30) * 30)
  let todayKey = localDateToday()
  var bars = ""
  for day in stats.days:
    let ratio =
      if maxMinutes > 0: min(100.0, day.minutes.float / maxMinutes.float * 100.0)
      else: 0.0
    let height = if day.minutes <= 0: 1.0 else: max(ratio, 2.0)
    let isToday = if day.date == todayKey: "true" else: "false"
    let isEmpty = if day.minutes <= 0: "true" else: "false"
    let value = if day.minutes > 0: f1(day.minutes.float / 60.0) else: ""
    let title = formatDayLong(day.date) & ": " & formatMinutes(day.minutes) &
      " across " & $day.sessions & " blocks"
    bars.add &"""
      <div class="bar-slot" data-today="{isToday}" data-empty="{isEmpty}">
        <span class="bar-value">{value}</span>
        <div class="bar-track"><div class="bar-fill" style="height:{f1(height)}%" title="{esc(title)}"></div></div>
        <span class="bar-label">{esc(day.label)}</span>
      </div>"""
  var axis = ""
  for value in [maxMinutes, maxMinutes div 2, 0]:
    let label = if value == 0: "0" else: formatAxis(value)
    axis.add "<span>" & esc(label) & "</span>"
  &"""
  <div class="chart-body">
    <div class="chart-axis-rail" aria-hidden="true">{axis}</div>
    <div class="bars" role="group" aria-label="Deep work hours per day for the last seven days">{bars}</div>
  </div>"""

proc projectOptionsHtml*(projects: seq[Project], selectedId: int64,
                         includeAll: bool): string =
  var options = ""
  if includeAll:
    let selected = if selectedId == 0: " selected" else: ""
    options.add &"""<option value="0"{selected}>All projects</option>"""
  else:
    let selected = if selectedId == 0: " selected" else: ""
    options.add &"""<option value="0"{selected}>Unassigned</option>"""
  for project in projects:
    if project.archived:
      continue
    let selected = if project.id == selectedId: " selected" else: ""
    options.add &"""<option value="{project.id}"{selected}>{esc(project.name)}</option>"""
  options

proc projectFilterRadiosHtml*(projects: seq[Project], selectedId: int64): string =
  let allChecked = if selectedId == 0: " checked" else: ""
  var html = &"""<label class="radio-row"><input type="radio" name="project_id" value="0"{allChecked}><span>All projects</span></label>"""
  for project in projects:
    let checked = if project.id == selectedId: " checked" else: ""
    html.add &"""<label class="radio-row"><input type="radio" name="project_id" value="{project.id}"{checked}>{dot(project.color)}<span>{esc(project.name)}</span></label>"""
  html

proc projectChip*(session: FocusSession): string =
  let color = session.projectColorOr()
  &"""{dot(color)}<span class="chip-label">{esc(session.projectLabel())}</span>"""

proc deltaLabel*(current, previous: int): string =
  if previous <= 0:
    return if current > 0: "first week on record" else: "no completed blocks yet"
  let change = (current.float - previous.float) / previous.float * 100.0
  let arrow = if change >= 0: "&#9650;" else: "&#9660;"
  let magnitude = $int(round(abs(change)))
  &"""{arrow} {magnitude}% vs previous 7 days"""
