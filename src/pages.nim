## Page builders. Each proc returns a complete HTML document body (the shell is
## added by `publicLayout` / `appLayout`).

import std/[strutils, options, times, math]
import strformat
import config, models, timeutil, views

type
  DashboardContext* = object
    user*: User
    snapshot*: TimerSnapshot
    projects*: seq[Project]
    stats*: WeeklyStats
    recent*: seq[FocusSession]
    chartProjectId*: int64

  LedgerContext* = object
    user*: User
    projects*: seq[Project]
    ledger*: Ledger
    filter*: LedgerFilter

  ProjectsContext* = object
    user*: User
    projects*: seq[Project]

proc landingPage*(): string
proc loginPage*(prefillDemo: bool, error = "", email = "", nextPath = ""): string
proc signupPage*(error = "", field = "", displayName = "", email = ""): string

# ---------------------------------------------------------------------------
# Public pages
# ---------------------------------------------------------------------------

proc landingPage*(): string =
  let body = &"""
<section class="hero">
  <div class="hero-copy">
    <p class="eyebrow">Nim + Jester &middot; SQLite &middot; self-hosted</p>
    <h1>Deep work you can account for.</h1>
    <p class="lede">Focusbloom runs 25/5 and 50/10 focus cycles, files every block under a
      project, counts the interruptions you actually had, and turns the week into hours
      you can point at.</p>
    <ul class="feature-list">
      <li>{glyph()} <strong>25/5 and 50/10 cycles</strong> with a 20-minute long break after every fourth completed block.</li>
      <li>{glyph()} <strong>Project tags</strong> keep thesis, client and reading time apart.</li>
      <li>{glyph()} <strong>Interruption counter</strong> per block &mdash; stored, shown on the timer and in the ledger.</li>
      <li>{glyph()} <strong>Weekly hours chart</strong> built only from finished blocks.</li>
    </ul>
    <div class="cta-row">
      <a class="btn btn-accent" href="/login?demo=1">Sign in with the demo account</a>
      <a class="btn" href="/signup">Create your own account</a>
    </div>
  </div>
  <aside class="hero-panel panel panel-raised">
    <h2 class="panel-title">Demo ledger</h2>
    <dl class="creds">
      <div><dt>Email</dt><dd class="mono">cenius@cenius.ai</dd></div>
      <div><dt>Password</dt><dd class="mono">cenius</dd></div>
    </dl>
    <p class="meta">Seeded with five projects and two weeks of completed blocks, so the
      ledger and the chart open with real history.</p>
    <h2 class="panel-title">How a block runs</h2>
    <ol class="cycle-steps">
      <li><span class="mono">25:00</span> focus, tagged to a project</li>
      <li><span class="mono">05:00</span> short break</li>
      <li><span class="mono">&times;4</span> then a <span class="mono">20:00</span> long break</li>
    </ol>
    <p class="meta">Every completed block is stored server-side, so reloading the page never
      loses focus time or interruption counts.</p>
  </aside>
</section>
<section class="landing-strip">
  <article class="panel">
    <h2 class="panel-title">Server-authoritative timer</h2>
    <p>Remaining time is derived from stored timestamps. Pause, reload or switch tabs and the
      clock is still honest &mdash; a paused block never accrues focus time.</p>
  </article>
  <article class="panel">
    <h2 class="panel-title">A ledger, not a scoreboard</h2>
    <p>Date, project, cycle, focused minutes, interruptions and status for every block, with
      filters by project and date range.</p>
  </article>
  <article class="panel">
    <h2 class="panel-title">Runs anywhere</h2>
    <p>One SQLite file, no external services, no CDNs and no build step for the UI. Clone,
      build, seed and open it.</p>
  </article>
</section>"""
  publicLayout("Focusbloom Deep Work Ledger — 25/5 and 50/10 focus cycles", body, "landing")

proc loginPage*(prefillDemo: bool, error = "", email = "", nextPath = ""): string =
  let emailValue = if email.len > 0: email elif prefillDemo: DemoEmail else: ""
  let passwordValue = if prefillDemo and email.len == 0: DemoPassword else: ""
  let formError =
    if error.len > 0: """<p class="form-error" data-form-error role="alert">""" & esc(error) & "</p>"
    else: """<p class="form-error" data-form-error role="alert" hidden></p>"""
  let nextField =
    if nextPath.len > 0:
      "<input type=\"hidden\" name=\"next\" value=\"" & esc(nextPath) & "\">"
    else: ""
  let body = &"""
<section class="auth-shell">
  <div class="auth-card panel panel-raised">
    <p class="eyebrow">Deep Work Ledger</p>
    <h1>Sign in</h1>
    <p class="lede">Pick up your ledger where you left it.</p>
    <div class="demo-hint">
      <span class="brand-glyph" aria-hidden="true">&#9670;</span>
      <div class="demo-hint-copy">
        <p><strong>Demo:</strong> <span class="mono">cenius@cenius.ai</span> / <span class="mono">cenius</span></p>
        <p class="meta">The seeded account owns five projects and two weeks of finished blocks.</p>
      </div>
      <button type="button" class="btn btn-sm" data-demo-fill>Use demo credentials</button>
    </div>
    <form id="login-form" data-auth-form="login" method="post" action="/login" novalidate>
      {nextField}
      <div class="field">
        <label for="login-email">Email</label>
        <input id="login-email" name="email" type="email" autocomplete="username"
               inputmode="email" value="{esc(emailValue)}" required>
        <p class="field-error" data-error-for="email" role="alert"></p>
      </div>
      <div class="field">
        <label for="login-password">Password</label>
        <div class="input-row">
          <input id="login-password" name="password" type="password"
                 autocomplete="current-password" value="{esc(passwordValue)}" required>
          <button type="button" class="btn btn-quiet btn-sm" data-toggle-password="login-password"
                  aria-pressed="false">Show</button>
        </div>
        <p class="field-error" data-error-for="password" role="alert"></p>
      </div>
      {formError}
      <button type="submit" class="btn btn-primary btn-block" data-submit>Sign in</button>
    </form>
    <p class="meta">No account yet? <a href="/signup">Create one</a> &middot; <a href="/">Back to the overview</a></p>
  </div>
</section>"""
  publicLayout("Sign in — Focusbloom Deep Work Ledger", body, "login")

proc signupPage*(error = "", field = "", displayName = "", email = ""): string =
  let formError =
    if error.len > 0 and field.len == 0:
      """<p class="form-error" data-form-error role="alert">""" & esc(error) & "</p>"
    else: """<p class="form-error" data-form-error role="alert" hidden></p>"""
  let nameError = if field == "display_name": esc(error) else: ""
  let emailError = if field == "email": esc(error) else: ""
  let passwordError = if field == "password": esc(error) else: ""
  let body = &"""
<section class="auth-shell">
  <div class="auth-card panel panel-raised">
    <p class="eyebrow">Deep Work Ledger</p>
    <h1>Create an account</h1>
    <p class="lede">Your projects, blocks and interruptions stay on this machine.</p>
    <form id="signup-form" data-auth-form="signup" method="post" action="/signup" novalidate>
      <div class="field">
        <label for="signup-name">Name</label>
        <input id="signup-name" name="display_name" type="text" autocomplete="name"
               maxlength="60" value="{esc(displayName)}" required>
        <p class="field-error" data-error-for="display_name" role="alert">{nameError}</p>
      </div>
      <div class="field">
        <label for="signup-email">Email</label>
        <input id="signup-email" name="email" type="email" autocomplete="username"
               inputmode="email" maxlength="254" value="{esc(email)}" required>
        <p class="field-error" data-error-for="email" role="alert">{emailError}</p>
      </div>
      <div class="field">
        <label for="signup-password">Password</label>
        <div class="input-row">
          <input id="signup-password" name="password" type="password"
                 autocomplete="new-password" required>
          <button type="button" class="btn btn-quiet btn-sm" data-toggle-password="signup-password"
                  aria-pressed="false">Show</button>
        </div>
        <p class="field-hint">At least 8 characters, with letters and a number.</p>
        <p class="field-error" data-error-for="password" role="alert">{passwordError}</p>
      </div>
      {formError}
      <button type="submit" class="btn btn-primary btn-block" data-submit>Create account</button>
    </form>
    <p class="meta">Already have an account? <a href="/login">Sign in</a> &middot; <a href="/">Back to the overview</a></p>
  </div>
</section>"""
  publicLayout("Create an account — Focusbloom Deep Work Ledger", body, "signup")

# ---------------------------------------------------------------------------
# Authenticated components
# ---------------------------------------------------------------------------

proc timerPanelHtml(ctx: DashboardContext): string =
  let snapshot = ctx.snapshot
  let phase = snapshot.phase
  let hasSession = snapshot.hasSession
  let running = hasSession and snapshot.session.status == StatusRunning
  let paused = hasSession and snapshot.session.status == StatusPaused
  let idle = phase == PhaseIdle
  let breakPhase = phase.isBreak

  let clock = if idle: "25:00" else: formatClock(snapshot.remainingSeconds)
  var caption = "Ready when you are. Pick a cycle, tag a project, then start a block."
  if running:
    caption = "Focus block running on " & projectLabel(snapshot.session) & "."
  elif paused:
    caption = "Paused. The clock is frozen until you resume."
  elif phase == PhaseShortBreak:
    caption = "Short break. Your finished block is already in the ledger."
  elif phase == PhaseLongBreak:
    caption = "Long break after four completed blocks today."
  let interruptions =
    if hasSession: snapshot.session.interruptionCount else: 0
  let finished = snapshot.completedToday mod BlocksPerLongBreak

  var dots = ""
  for index in 0 ..< BlocksPerLongBreak:
    let done = if index < finished: "true" else: "false"
    dots.add &"""<span class="block-dot" data-done="{done}"></span>"""

  let hideWhenActive = if idle: "" else: " hidden"
  let showControls = running or paused or hasSession or breakPhase
  let controlsHidden = if showControls: "" else: " hidden"
  var pauseHidden = " hidden"
  var resumeHidden = " hidden"
  var sessionHidden = " hidden"
  var advanceHidden = " hidden"
  if running:
    pauseHidden = ""
  if paused:
    resumeHidden = ""
  if hasSession:
    sessionHidden = ""
  if breakPhase:
    advanceHidden = ""

  &"""
<section class="panel panel-raised timer-panel" data-timer>
  <header class="panel-head">
    <h2 class="panel-title">Focus timer</h2>
    {phasePill(phase)}
  </header>
  <div class="timer-body">
    <div class="timer-main">
      <p class="timer-clock" data-clock>{clock}</p>
      <p class="timer-caption" data-caption>{esc(caption)}</p>
    </div>
    <div class="timer-side">
      <p class="meta-label">Interruptions</p>
      <p class="timer-count" data-interruptions>{interruptions}</p>
      <div class="blocks" data-blocks role="img" aria-label="{snapshot.completedToday} of {BlocksPerLongBreak} blocks completed toward a long break">{dots}</div>
      <p class="meta" data-blocks-label>{snapshot.blocksUntilLongBreak} more blocks to a 20-minute break</p>
    </div>
  </div>
  <form class="start-form" data-start-form{hideWhenActive}>
    <fieldset class="cycle-picker">
      <legend class="meta-label">Cycle</legend>
      <div class="cycle-options">
        <label class="cycle-option">
          <input type="radio" name="mode" value="25_5" checked>
          <span class="cycle-copy"><span class="cycle-name">25 / 5</span><span class="cycle-detail">25 min focus, 5 min break</span></span>
        </label>
        <label class="cycle-option">
          <input type="radio" name="mode" value="50_10">
          <span class="cycle-copy"><span class="cycle-name">50 / 10</span><span class="cycle-detail">50 min focus, 10 min break</span></span>
        </label>
      </div>
    </fieldset>
    <div class="start-grid">
      <div class="field">
        <label for="start-project">Project</label>
        <select id="start-project" name="project_id">{projectOptionsHtml(ctx.projects, 0, false)}</select>
      </div>
      <div class="field">
        <label for="start-note">Note <span class="field-hint">optional</span></label>
        <input id="start-note" name="note" type="text" maxlength="140" placeholder="What are you working on?">
      </div>
    </div>
    <button class="btn btn-accent btn-block" type="submit" data-submit>Start focus block</button>
  </form>
  <div class="timer-controls" data-controls{controlsHidden}>
    <button type="button" class="btn btn-primary" data-action="pause"{pauseHidden}>Pause</button>
    <button type="button" class="btn btn-primary" data-action="resume"{resumeHidden}>Resume</button>
    <button type="button" class="btn" data-action="interrupt"{sessionHidden}>Log interruption</button>
    <button type="button" class="btn" data-action="complete"{sessionHidden}>Complete block</button>
    <button type="button" class="btn btn-accent" data-action="advance"{advanceHidden}>End break</button>
  </div>
</section>"""

proc chartPanelHtml(ctx: DashboardContext): string =
  let stats = ctx.stats
  let chartBody =
    if stats.totalMinutes <= 0:
      emptyState(
        "No completed blocks in the last seven days.",
        "Finish a 25/5 or 50/10 block and it lands here with its project tag.",
        """<a class="btn btn-accent" href="#start-project">Start a focus block</a>"""
      )
    else:
      chartBarsHtml(stats)
  var peak = 0
  for day in stats.days:
    peak = max(peak, day.minutes)
  var peakLabel = ""
  for day in stats.days:
    if day.minutes == peak and peak > 0:
      peakLabel = formatDayLong(day.date) & " — " & formatMinutes(peak)
      break
  &"""
<section class="panel chart-panel">
  <header class="panel-head">
    <div>
      <h2 class="panel-title">Deep work &middot; last 7 days</h2>
      <p class="meta"><span class="mono" data-chart-total>{formatHours(stats.totalMinutes)}</span> hours across
        <span class="mono" data-chart-count>{stats.sessionCount}</span> completed blocks</p>
    </div>
    <form class="inline-form" method="get" action="/dashboard">
      <label class="visually-hidden" for="chart-project">Filter chart by project</label>
      <select id="chart-project" name="project_id" data-chart-project>{projectOptionsHtml(ctx.projects, ctx.chartProjectId, true)}</select>
      <button class="btn btn-sm" type="submit">Apply</button>
    </form>
  </header>
  <div class="chart-plot" data-chart-plot>{chartBody}</div>
  <p class="chart-caption meta" data-chart-caption>{esc(peakLabel)}</p>
</section>"""

proc sessionTableHtml*(sessions: seq[FocusSession], emptyTitle, emptyHint: string): string =
  if sessions.len == 0:
    return emptyState(emptyTitle, emptyHint,
      """<a class="btn btn-accent" href="/dashboard#start-project">Start a focus block</a>""")
  var rows = ""
  for session in sessions:
    rows.add &"""
      <tr>
        <td data-label="When"><a class="row-link" href="/sessions/{session.id}">{esc(formatDateTime(session.startedAt))}</a></td>
        <td data-label="Project"><span class="chip">{projectChip(session)}</span></td>
        <td data-label="Cycle"><span class="mono">{esc(modeShortLabel(session.mode))}</span></td>
        <td data-label="Focused" class="num">{esc(formatSecondsAsMinutes(session.focusedSeconds))}</td>
        <td data-label="Interruptions" class="num">{session.interruptionCount}</td>
        <td data-label="Status">{statusPill(session.status)}</td>
      </tr>"""
  &"""
<table class="table ledger-table">
  <caption class="visually-hidden">Focus blocks, most recent first</caption>
  <thead>
    <tr>
      <th scope="col">When</th>
      <th scope="col">Project</th>
      <th scope="col">Cycle</th>
      <th scope="col" class="num">Focused</th>
      <th scope="col" class="num">Interruptions</th>
      <th scope="col">Status</th>
    </tr>
  </thead>
  <tbody>{rows}</tbody>
</table>"""

proc railKpiHtml(ctx: DashboardContext): string =
  let stats = ctx.stats
  let completed = stats.sessionCount
  let average =
    if completed > 0: int(round(stats.totalMinutes.float / float(completed))) else: 0
  &"""
<section class="panel rail-panel">
  <h2 class="panel-title">This week</h2>
  <dl class="kpi-list">
    <div class="kpi">
      <dt>Deep work</dt>
      <dd class="kpi-value"><span class="mono">{formatHours(stats.totalMinutes)}</span><span class="kpi-unit">h</span></dd>
      <p class="kpi-delta">{deltaLabel(stats.totalMinutes, stats.previousTotalMinutes)}</p>
    </div>
    <div class="kpi">
      <dt>Completed blocks</dt>
      <dd class="kpi-value"><span class="mono">{completed}</span></dd>
    </div>
    <div class="kpi">
      <dt>Interruptions</dt>
      <dd class="kpi-value"><span class="mono">{stats.interruptionCount}</span></dd>
    </div>
    <div class="kpi">
      <dt>Average block</dt>
      <dd class="kpi-value"><span class="mono">{average}</span><span class="kpi-unit">min</span></dd>
    </div>
  </dl>
</section>"""

proc railProjectsHtml(ctx: DashboardContext): string =
  var items = ""
  var shown = 0
  for project in ctx.projects:
    if project.archived:
      continue
    shown += 1
    items.add &"""
      <li><a class="facet-link" href="/sessions?project_id={project.id}">
        {dot(project.color)}<span class="facet-name">{esc(project.name)}</span>
        <span class="facet-meta">{project.sessionCount} blocks</span>
      </a></li>"""
  if shown == 0:
    items = """<li class="facet-empty meta">No projects yet &mdash; add one to tag your blocks.</li>"""
  &"""
<section class="panel rail-panel">
  <header class="rail-head">
    <h2 class="panel-title">Projects</h2>
    <a class="link-sm" href="/projects">Manage</a>
  </header>
  <ul class="facet-list">{items}</ul>
  <a class="btn btn-block btn-sm" href="/projects#new-project">New project</a>
</section>"""

proc railRulesHtml(): string =
  &"""
<section class="panel rail-panel">
  <h2 class="panel-title">Cycle rules</h2>
  <ul class="rule-list">
    <li>{glyph()} 25/5 &mdash; 25 minutes focus, 5 minute break</li>
    <li>{glyph()} 50/10 &mdash; 50 minutes focus, 10 minute break</li>
    <li>{glyph()} Every fourth completed block starts a 20 minute long break</li>
    <li>{glyph()} Paused time never counts as focus time</li>
  </ul>
</section>"""

# ---------------------------------------------------------------------------
# Dashboard
# ---------------------------------------------------------------------------

proc dashboardPage*(ctx: DashboardContext): string =
  let snapshot = ctx.snapshot
  let todayLabel = now().local.format("dddd d MMMM")
  let weekBlocks = if ctx.stats.sessionCount == 0: "no blocks this week" else: $ctx.stats.sessionCount & " blocks this week"
  let subtitle = &"""{todayLabel} &middot; {snapshot.completedToday} completed today &middot; {weekBlocks}"""
  let head = pageHead(
    "Today&rsquo;s deep work",
    subtitle,
    """<a class="btn" href="/sessions">Open ledger</a>"""
  )
  let body = &"""
{head}
<div class="workspace">
  <aside class="rail" aria-label="Filters and summary">
    {railKpiHtml(ctx)}
    {railProjectsHtml(ctx)}
    {railRulesHtml()}
  </aside>
  <div class="canvas">
    {timerPanelHtml(ctx)}
    {chartPanelHtml(ctx)}
    <section class="panel">
      <header class="panel-head">
        <h2 class="panel-title">Recent blocks</h2>
        <a class="link-sm" href="/sessions">All sessions</a>
      </header>
      <div data-recent-sessions>
        {sessionTableHtml(ctx.recent, "No blocks yet.", "Start a focus block and it appears here the moment it is finished.")}
      </div>
    </section>
  </div>
</div>"""
  appLayout(ctx.user, "dashboard", "Dashboard — Focusbloom Deep Work Ledger", body)

# ---------------------------------------------------------------------------
# Ledger
# ---------------------------------------------------------------------------

proc ledgerPage*(ctx: LedgerContext): string =
  let count = ctx.ledger.sessions.len
  let totalMinutes = int(round(ctx.ledger.totalFocusedSeconds.float / 60.0))
  let subtitle =
    &"""{count} blocks &middot; {formatHours(totalMinutes)} hours &middot; {ctx.ledger.totalInterruptions} interruptions"""
  let head = pageHead(
    "Session ledger",
    subtitle,
    """<a class="btn btn-accent" href="/dashboard#start-project">Start a focus block</a>"""
  )
  let filter = ctx.filter
  var activeFilters = ""
  if filter.projectId > 0:
    for project in ctx.projects:
      if project.id == filter.projectId:
        activeFilters.add &"""<span class="chip">{dot(project.color)}{esc(project.name)}</span> """
  if filter.fromDate.len > 0 or filter.toDate.len > 0:
    activeFilters.add &"""<span class="chip">{esc(formatDayLong(if filter.fromDate.len > 0: filter.fromDate else: filter.toDate))}</span>"""
  let hasFilter = filter.projectId > 0 or filter.fromDate.len > 0 or filter.toDate.len > 0
  let emptyTitle = if hasFilter: "No blocks match this filter." else: "No blocks yet."
  let emptyHint =
    if hasFilter: "Clear the filters, or start a block and it will appear here."
    else: "Start a focus block and it will appear here when you finish."
  let filterNote =
    if activeFilters.len > 0:
      &"""<p class="filter-note meta">Filtered by {activeFilters}<a class="link-sm" href="/sessions">Clear</a></p>"""
    else:
      ""

  var body = &"""
{head}
<div class="workspace">
  <aside class="rail" aria-label="Ledger filters">
    <form class="panel rail-panel filter-form" method="get" action="/sessions">
      <h2 class="panel-title">Filters</h2>
      <fieldset class="field filter-group">
        <legend class="meta-label">Project</legend>
        <div class="radio-list">{projectFilterRadiosHtml(ctx.projects, filter.projectId)}</div>
      </fieldset>
      <div class="field">
        <label for="filter-from">From</label>
        <input id="filter-from" type="date" name="from" value="{esc(filter.fromDate)}">
      </div>
      <div class="field">
        <label for="filter-to">To</label>
        <input id="filter-to" type="date" name="to" value="{esc(filter.toDate)}">
      </div>
      <button class="btn btn-primary btn-block" type="submit">Apply filters</button>
      <a class="btn btn-quiet btn-block" href="/sessions">Clear filters</a>
    </form>
    <section class="panel rail-panel">
      <h2 class="panel-title">Totals</h2>
      <dl class="kpi-list">
        <div class="kpi"><dt>Blocks</dt><dd class="kpi-value"><span class="mono">{count}</span></dd></div>
        <div class="kpi"><dt>Focused</dt><dd class="kpi-value"><span class="mono">{formatHours(totalMinutes)}</span><span class="kpi-unit">h</span></dd></div>
        <div class="kpi"><dt>Interruptions</dt><dd class="kpi-value"><span class="mono">{ctx.ledger.totalInterruptions}</span></dd></div>
      </dl>
    </section>
  </aside>
  <div class="canvas">
    <section class="panel">
      <header class="panel-head">
        <h2 class="panel-title">Blocks</h2>
        <span class="meta">Most recent first</span>
      </header>
      {filterNote}
      {sessionTableHtml(ctx.ledger.sessions, emptyTitle, emptyHint)}
    </section>
  </div>
</div>"""
  appLayout(ctx.user, "sessions", "Session ledger — Focusbloom Deep Work Ledger", body)

# ---------------------------------------------------------------------------
# Session detail
# ---------------------------------------------------------------------------

proc sessionDetailPage*(user: User, session: FocusSession): string =
  let planned = max(1, session.plannedSeconds)
  let focused = session.focusedSeconds
  let paused = session.accumulatedPausedSeconds
  let focusPercent = min(100.0, focused.float / planned.float * 100.0)
  let pausedPercent = min(100.0 - focusPercent, paused.float / planned.float * 100.0)
  let noteHtml =
    if session.note.len > 0:
      &"""<p class="detail-note">{esc(session.note)}</p>"""
    else:
      """<p class="meta">No note was attached to this block.</p>"""
  let liveNote =
    if session.status == StatusRunning or session.status == StatusPaused:
      """<p class="pill pill-focus">This block is still open</p>"""
    else:
      ""
  let detailHead = pageHead(
    "Focus block &middot; " & modeLabel(session.mode),
    formatDateTime(session.startedAt) & " &middot; " & projectLabel(session) &
      " &middot; " & statusLabel(session.status),
    "<a class=\"btn\" href=\"/dashboard\">Back to the timer</a>"
  )
  let body = &"""
<nav class="crumbs" aria-label="Breadcrumb">
  <a href="/sessions">&#8592; Session ledger</a>
</nav>
{detailHead}
<div class="detail-grid">
  <section class="panel">
    <h2 class="panel-title">Block</h2>
    <dl class="deflist">
      <div><dt>Project</dt><dd><span class="chip">{projectChip(session)}</span></dd></div>
      <div><dt>Cycle</dt><dd class="mono">{esc(modeLabel(session.mode))}</dd></div>
      <div><dt>Status</dt><dd>{statusPill(session.status)}</dd></div>
      <div><dt>Started</dt><dd>{esc(formatDateTime(session.startedAt))}</dd></div>
      <div><dt>Ended</dt><dd>{esc(if session.endedAt.len > 0: formatDateTime(session.endedAt) else: "still running")}</dd></div>
      <div><dt>Interruptions</dt><dd class="mono">{session.interruptionCount}</dd></div>
      <div><dt>Note</dt><dd>{noteHtml}</dd></div>
    </dl>
    {liveNote}
  </section>
  <section class="panel">
    <h2 class="panel-title">Time accounting</h2>
    <dl class="deflist">
      <div><dt>Planned</dt><dd class="mono">{esc(formatSecondsAsMinutes(planned))}</dd></div>
      <div><dt>Focused</dt><dd class="mono">{esc(formatSecondsAsMinutes(focused))}</dd></div>
      <div><dt>Paused</dt><dd class="mono">{esc(formatSecondsAsMinutes(paused))}</dd></div>
    </dl>
    <div class="split" role="img" aria-label="{esc(formatSecondsAsMinutes(focused))} focused and {esc(formatSecondsAsMinutes(paused))} paused out of {esc(formatSecondsAsMinutes(planned))} planned">
      <span class="split-focus" style="width:{formatFloat(focusPercent, ffDecimal, 1)}%"></span>
      <span class="split-paused" style="width:{formatFloat(pausedPercent, ffDecimal, 1)}%"></span>
    </div>
    <ul class="legend">
      <li><span class="legend-swatch legend-focus"></span>Focused time</li>
      <li><span class="legend-swatch legend-paused"></span>Paused time</li>
    </ul>
  </section>
</div>"""
  appLayout(user, "sessions", "Focus block — Focusbloom Deep Work Ledger", body)

# ---------------------------------------------------------------------------
# Projects
# ---------------------------------------------------------------------------

proc projectColorRadios(selected: string): string =
  var html = ""
  for index, color in ProjectPalette:
    let checked = if (selected.len > 0 and color == selected) or (selected.len == 0 and index == 0): " checked" else: ""
    html.add &"""<label class="swatch"><input type="radio" name="color" value="{color}"{checked}><span class="swatch-dot" style="background:{color}"></span><span class="visually-hidden">Colour {index + 1}</span></label>"""
  html

proc projectsPage*(ctx: ProjectsContext): string =
  let active = ctx.projects.len
  var rows = ""
  for project in ctx.projects:
    let statePill = if project.archived: pill("idle", "Archived") else: pill("done", "Active")
    let archiveLabel = if project.archived: "Unarchive" else: "Archive"
    let archiveFlag = if project.archived: "1" else: "0"
    rows.add &"""
      <tr>
        <td data-label="Project"><span class="chip">{dot(project.color)}<span class="chip-label">{esc(project.name)}</span></span></td>
        <td data-label="Blocks" class="num">{project.sessionCount}</td>
        <td data-label="Focused" class="num mono">{esc(formatSecondsAsMinutes(int(project.focusedSeconds)))}</td>
        <td data-label="Status">{statePill}</td>
        <td data-label="Actions" class="row-actions">
          <a class="btn btn-sm" href="/sessions?project_id={project.id}">Ledger</a>
          <button type="button" class="btn btn-sm" data-edit-project data-id="{project.id}"
                  data-name="{esc(project.name)}" data-color="{esc(project.color)}"
                  data-archived="{archiveFlag}">Edit</button>
          <button type="button" class="btn btn-sm" data-archive-project data-id="{project.id}"
                  data-archived="{archiveFlag}" data-name="{esc(project.name)}">{archiveLabel}</button>
          <button type="button" class="btn btn-sm btn-danger-quiet" data-delete-project
                  data-id="{project.id}" data-name="{esc(project.name)}">Delete</button>
        </td>
      </tr>"""
  if rows.len == 0:
    rows = """<tr><td colspan="5"><p class="meta">No projects yet. Name your first one on the left.</p></td></tr>"""
  let projectsHead = pageHead(
    "Projects",
    $active & " projects &middot; blocks stay in the ledger even when a project is deleted",
    ""
  )
  let body = &"""
{projectsHead}
<div class="workspace">
  <aside class="rail" aria-label="Create a project">
    <form class="panel rail-panel" id="new-project" data-project-create novalidate>
      <h2 class="panel-title">New project</h2>
      <div class="field">
        <label for="project-name">Name</label>
        <input id="project-name" name="name" type="text" maxlength="60" placeholder="Thesis chapter 4" required>
        <p class="field-error" data-error-for="name" role="alert"></p>
      </div>
      <fieldset class="field">
        <legend class="meta-label">Colour</legend>
        <div class="swatch-list">{projectColorRadios("")}</div>
      </fieldset>
      <button class="btn btn-accent btn-block" type="submit" data-submit>Add project</button>
      <p class="field-hint">Archived projects stay on old blocks but drop out of the start selector.</p>
    </form>
    <section class="panel rail-panel">
      <h2 class="panel-title">Why tags matter</h2>
      <ul class="rule-list">
        <li>{glyph()} The chart and the ledger can be filtered per project</li>
        <li>{glyph()} Deleting a project keeps its blocks as Unassigned</li>
      </ul>
    </section>
  </aside>
  <div class="canvas">
    <section class="panel">
      <header class="panel-head">
        <h2 class="panel-title">All projects</h2>
        <span class="meta">Including archived</span>
      </header>
      <table class="table project-table">
        <caption class="visually-hidden">Projects with block counts and focused time</caption>
        <thead>
          <tr>
            <th scope="col">Project</th>
            <th scope="col" class="num">Blocks</th>
            <th scope="col" class="num">Focused</th>
            <th scope="col">Status</th>
            <th scope="col" class="row-actions">Actions</th>
          </tr>
        </thead>
        <tbody>{rows}</tbody>
      </table>
    </section>
  </div>
</div>
<div class="slideover" data-slideover aria-hidden="true" hidden>
  <div class="slideover-backdrop" data-slideover-close></div>
  <aside class="slideover-panel" role="dialog" aria-modal="true" aria-labelledby="edit-project-title">
    <header class="panel-head">
      <h2 class="panel-title" id="edit-project-title">Edit project</h2>
      <button type="button" class="btn btn-quiet btn-sm" data-slideover-close aria-label="Close editor">Close</button>
    </header>
    <form data-project-edit novalidate>
      <div class="field">
        <label for="edit-project-name">Name</label>
        <input id="edit-project-name" name="name" type="text" maxlength="60" required>
        <p class="field-error" data-error-for="name" role="alert"></p>
      </div>
      <fieldset class="field">
        <legend class="meta-label">Colour</legend>
        <div class="swatch-list" data-edit-colors>{projectColorRadios("")}</div>
      </fieldset>
      <label class="check-row"><input type="checkbox" name="archived" value="1"><span>Archived (hidden from the start selector)</span></label>
      <div class="slideover-actions">
        <button type="submit" class="btn btn-primary" data-submit>Save changes</button>
        <button type="button" class="btn btn-quiet" data-slideover-close>Cancel</button>
      </div>
      <p class="form-error" data-form-error role="alert" hidden></p>
    </form>
  </aside>
</div>"""
  appLayout(ctx.user, "projects", "Projects — Focusbloom Deep Work Ledger", body)

# ---------------------------------------------------------------------------
# 404
# ---------------------------------------------------------------------------

proc notFoundPage*(user: Option[User]): string =
  let body = &"""
<section class="panel panel-raised notfound">
  <p class="eyebrow">404</p>
  <h1>That page is not in the ledger.</h1>
  <p class="lede">The link may be old, or the block may have been removed.</p>
  <div class="cta-row">
    <a class="btn btn-primary" href="/dashboard">Go to the dashboard</a>
    <a class="btn" href="/sessions">Open the ledger</a>
  </div>
</section>"""
  if user.isSome:
    appLayout(user.get, "", "Page not found — Focusbloom", body)
  else:
    publicLayout("Page not found — Focusbloom", body, "notfound")
