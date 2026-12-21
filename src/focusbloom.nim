## Focusbloom Deep Work Ledger — application entry point.
##
## Boot path: open/migrate SQLite, seed the demo ledger (idempotent), then serve
## server-rendered pages plus the JSON API the browser drives.

import std/[strutils, options, json, times, tables]
import jester
import config, timeutil, db, models, auth, middleware, projects, timer, sessions,
  seed, pages, api_json

loadDotEnv()
let databasePathValue = databasePath()
let database = initDatabase(databasePathValue)
let seedResult = seedDemo(database)
pruneExpiredSessions(database)

stderr.writeLine(
  "[focusbloom] database " & databasePathValue &
  " (journal=" & database.journalMode() &
  ", foreign_keys=" & $database.foreignKeysEnabled() & ")"
)
stderr.writeLine(
  "[focusbloom] demo ledger ready: user " &
  (if seedResult.createdUser: "created" else: "present") &
  ", " & $seedResult.projectCount & " projects, " &
  $seedResult.sessionCount & " sessions"
)

template setSessionCookie(token: string, expiry: DateTime) =
  setCookie(
    SessionCookieName, token,
    expires = expiry,
    sameSite = Lax,
    secure = false,
    httpOnly = true,
    path = "/"
  )

template clearSessionCookie() =
  setCookie(
    SessionCookieName, "",
    expires = (getTime() + initTimeInterval(days = -1)).utc,
    sameSite = Lax,
    secure = false,
    httpOnly = true,
    path = "/"
  )

proc routeId(request: Request): int64 =
  let raw = request.params.getOrDefault("id", "")
  try:
    parseBiggestInt(raw)
  except ValueError:
    0'i64

proc safeNextPath(value: string): string =
  ## Only same-origin absolute paths are honoured as post-login targets.
  let trimmed = value.strip()
  if trimmed.len < 2 or trimmed[0] != '/' or trimmed[1] == '/':
    return ""
  trimmed

let listenPort = portFromEnv()  # default 5000: `port = Port(5000)` with a PORT override

settings:
  port = Port(listenPort)
  bindAddr = "0.0.0.0"
  staticDir = staticDir()

routes:
  before:
    applySecurityHeaders()

  # -- Pages ---------------------------------------------------------------

  get "/":
    let user = currentUser(database, request)
    if user.isSome:
      redirect("/dashboard")
    resp landingPage()

  get "/login":
    let user = currentUser(database, request)
    if user.isSome:
      redirect("/dashboard")
    let prefill = request.params.getOrDefault("demo", "") == "1"
    resp loginPage(prefill, nextPath = safeNextPath(request.params.getOrDefault("next", "")))

  post "/login":
    # No-JavaScript fallback: the same form posts here and the server redirects.
    if not isSameOriginWrite(request):
      redirect("/login")
    let email = request.params.getOrDefault("email", "")
    let password = request.params.getOrDefault("password", "")
    let nextPath = safeNextPath(request.params.getOrDefault("next", ""))
    if not loginAllowed("login:" & normalizeEmail(email)):
      resp Http429, loginPage(false, "Too many attempts. Wait a few minutes and try again.",
                              email, nextPath)
    if authenticate(database, email, password) == authOk:
      let user = findUserByEmail(database, email).get
      let ticket = openSession(database, user.id)
      setSessionCookie(ticket.token, (getTime() + initTimeInterval(days = SessionLifetimeDays)).utc)
      redirect(if nextPath.len > 0: nextPath else: "/dashboard")
    resp Http401, loginPage(false, "Email or password is incorrect.", email, nextPath)

  post "/signup":
    if not isSameOriginWrite(request):
      redirect("/signup")
    let displayName = request.params.getOrDefault("display_name", "")
    let email = request.params.getOrDefault("email", "")
    let password = request.params.getOrDefault("password", "")
    let nameProblem = displayNameProblem(displayName)
    if nameProblem.len > 0:
      resp Http400, signupPage(nameProblem, "display_name", displayName, email)
    if not validEmail(email):
      resp Http400, signupPage("Enter a valid email address.", "email", displayName, email)
    let passwordMessage = passwordProblem(password)
    if passwordMessage.len > 0:
      resp Http400, signupPage(passwordMessage, "password", displayName, email)
    if emailTaken(database, email):
      resp Http409, signupPage("An account with that email already exists.", "email",
                               displayName, email)
    let userId = createUser(database, email, displayName, hashPassword(password))
    ensureTimerState(database, userId)
    let ticket = openSession(database, userId)
    setSessionCookie(ticket.token, (getTime() + initTimeInterval(days = SessionLifetimeDays)).utc)
    redirect("/dashboard")

  get "/signup":
    let user = currentUser(database, request)
    if user.isSome:
      redirect("/dashboard")
    resp signupPage()

  get "/dashboard":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      redirect("/login?next=%2Fdashboard")
    let user = maybeUser.get
    let chartProjectId = queryInt(request, "project_id")
    let context = DashboardContext(
      user: user,
      snapshot: snapshot(database, user.id),
      projects: listProjects(database, user.id),
      stats: weeklyStats(database, user.id, chartProjectId),
      recent: recentSessions(database, user.id, 6),
      chartProjectId: chartProjectId
    )
    resp dashboardPage(context)

  get "/sessions":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      redirect("/login?next=%2Fsessions")
    let user = maybeUser.get
    let fromDate = queryStr(request, "from")
    let toDate = queryStr(request, "to")
    let filter = LedgerFilter(
      projectId: queryInt(request, "project_id"),
      fromDate: if parseDateKey(fromDate): fromDate else: "",
      toDate: if parseDateKey(toDate): toDate else: "",
      limit: 200
    )
    let context = LedgerContext(
      user: user,
      projects: listProjects(database, user.id),
      ledger: listLedger(database, user.id, filter),
      filter: filter
    )
    resp ledgerPage(context)

  get "/sessions/@id":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      redirect("/login?next=%2Fsessions")
    let user = maybeUser.get
    let session = getSession(database, user.id, routeId(request))
    if session.isNone:
      resp Http404, notFoundPage(some(user))
    resp sessionDetailPage(user, session.get)

  get "/projects":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      redirect("/login?next=%2Fprojects")
    let user = maybeUser.get
    resp projectsPage(ProjectsContext(user: user, projects: listProjects(database, user.id)))

  get "/health":
    resp "ok", "text/plain"

  post "/logout":
    if not isSameOriginWrite(request):
      redirect("/")
    closeSession(database, sessionToken(request))
    clearSessionCookie()
    redirect("/")

  # -- Auth API ------------------------------------------------------------

  post "/api/auth/signup":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let body = parseJsonBody(request)
    if body.isNil:
      sendError(Http400, "Send a JSON body.")
    let displayName = strField(body, "display_name")
    let email = strField(body, "email")
    let password = strField(body, "password")
    let nameProblem = displayNameProblem(displayName)
    if nameProblem.len > 0:
      sendError(Http400, nameProblem, "display_name")
    if not validEmail(email):
      sendError(Http400, "Enter a valid email address.", "email")
    let passwordMessage = passwordProblem(password)
    if passwordMessage.len > 0:
      sendError(Http400, passwordMessage, "password")
    if emailTaken(database, email):
      sendError(Http409, "An account with that email already exists.", "email")
    let userId = createUser(database, email, displayName, hashPassword(password))
    ensureTimerState(database, userId)
    let ticket = openSession(database, userId)
    setSessionCookie(ticket.token, (getTime() + initTimeInterval(days = SessionLifetimeDays)).utc)
    sendJson(Http200, %*{"user": toJson(findUserById(database, userId).get)})

  post "/api/auth/login":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let body = parseJsonBody(request)
    if body.isNil:
      sendError(Http400, "Send a JSON body.")
    let email = normalizeEmail(strField(body, "email"))
    let password = strField(body, "password")
    if email.len == 0 or password.len == 0:
      sendError(Http400, "Enter your email and password.")
    if not loginAllowed("login:" & email):
      resp Http429, $errorJson("Too many attempts. Wait a few minutes and try again."),
        "application/json"
    if authenticate(database, email, password) != authOk:
      sendError(Http401, "Email or password is incorrect.")
    let user = findUserByEmail(database, email).get
    let ticket = openSession(database, user.id)
    setSessionCookie(ticket.token, (getTime() + initTimeInterval(days = SessionLifetimeDays)).utc)
    sendJson(Http200, %*{"user": toJson(user)})

  post "/api/auth/logout":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    closeSession(database, sessionToken(request))
    clearSessionCookie()
    sendJson(Http200, %*{"ok": true})

  get "/api/auth/me":
    let user = currentUser(database, request)
    if user.isNone:
      sendError(Http401, "Not signed in.")
    sendJson(Http200, %*{"user": toJson(user.get)})

  # -- Projects API --------------------------------------------------------

  get "/api/projects":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    sendJson(Http200, %*{"projects": toJsonList(listProjects(database, maybeUser.get.id))})

  post "/api/projects":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    let user = maybeUser.get
    let body = parseJsonBody(request)
    if body.isNil:
      sendError(Http400, "Send a JSON body.")
    let name = strField(body, "name")
    let color = strField(body, "color", "#5B8C51")
    let problem = projectNameProblem(name)
    if problem.len > 0:
      sendError(Http400, problem, "name")
    if not isValidColor(color):
      sendError(Http400, "Pick a colour from the palette.", "color")
    if projectNameTaken(database, user.id, name):
      sendError(Http409, "You already have a project with that name.", "name")
    let projectId = createProject(database, user.id, name, color)
    sendJson(Http201, %*{"project": toJson(getProject(database, user.id, projectId).get)})

  patch "/api/projects/@id":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    let user = maybeUser.get
    let projectId = routeId(request)
    let existing = getProject(database, user.id, projectId)
    if existing.isNone:
      sendError(Http404, "Project not found.")
    let body = parseJsonBody(request)
    if body.isNil:
      sendError(Http400, "Send a JSON body.")
    var name = existing.get.name
    var color = existing.get.color
    var archived = existing.get.archived
    if body.kind == JObject and body.hasKey("name"):
      name = strField(body, "name")
      let problem = projectNameProblem(name)
      if problem.len > 0:
        sendError(Http400, problem, "name")
      if projectNameTaken(database, user.id, name, projectId):
        sendError(Http409, "You already have a project with that name.", "name")
    if body.kind == JObject and body.hasKey("color"):
      color = strField(body, "color")
      if not isValidColor(color):
        sendError(Http400, "Pick a colour from the palette.", "color")
    if body.kind == JObject and body.hasKey("archived"):
      archived = boolField(body, "archived", existing.get.archived)
    discard saveProject(database, user.id, projectId, name, color, archived)
    sendJson(Http200, %*{"project": toJson(getProject(database, user.id, projectId).get)})

  delete "/api/projects/@id":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    if not deleteProject(database, maybeUser.get.id, routeId(request)):
      sendError(Http404, "Project not found.")
    sendJson(Http200, %*{"ok": true})

  # -- Timer API -----------------------------------------------------------

  get "/api/timer":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    sendJson(Http200, toJson(snapshot(database, maybeUser.get.id)))

  post "/api/timer/start":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    let body = parseJsonBody(request)
    let mode = strField(body, "mode", Mode25)
    if not isValidMode(mode):
      sendError(Http400, "Choose the 25/5 or 50/10 cycle.", "mode")
    try:
      let timerSnapshot = startFocus(
        database, maybeUser.get.id, mode,
        intField(body, "project_id"), strField(body, "note")
      )
      sendJson(Http200, toJson(timerSnapshot))
    except TimerConflict as error:
      sendError(Http409, error.msg)

  post "/api/timer/pause":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    try:
      sendJson(Http200, toJson(pauseFocus(database, maybeUser.get.id)))
    except TimerNotRunning as error:
      sendError(Http409, error.msg)

  post "/api/timer/resume":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    try:
      sendJson(Http200, toJson(resumeFocus(database, maybeUser.get.id)))
    except TimerNotRunning as error:
      sendError(Http409, error.msg)

  post "/api/timer/interrupt":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    try:
      sendJson(Http200, toJson(interruptFocus(database, maybeUser.get.id)))
    except TimerNotRunning as error:
      sendError(Http409, error.msg)

  post "/api/timer/complete":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    try:
      sendJson(Http200, toJson(completeFocus(database, maybeUser.get.id)))
    except TimerNotRunning as error:
      sendError(Http409, error.msg)

  post "/api/timer/advance":
    if not isSameOriginWrite(request):
      sendError(Http403, "This request was blocked.")
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    try:
      sendJson(Http200, toJson(advanceTimer(database, maybeUser.get.id)))
    except TimerConflict as error:
      sendError(Http409, error.msg)

  # -- Ledger and chart API ------------------------------------------------

  get "/api/sessions":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    let fromDate = queryStr(request, "from")
    let toDate = queryStr(request, "to")
    if not parseDateKey(fromDate):
      sendError(Http400, "Use YYYY-MM-DD for the from date.", "from")
    if not parseDateKey(toDate):
      sendError(Http400, "Use YYYY-MM-DD for the to date.", "to")
    let filter = LedgerFilter(
      projectId: queryInt(request, "project_id"),
      fromDate: fromDate,
      toDate: toDate,
      limit: int(queryInt(request, "limit", 200))
    )
    sendJson(Http200, toJson(listLedger(database, maybeUser.get.id, filter)))

  get "/api/sessions/@id":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    let session = getSession(database, maybeUser.get.id, routeId(request))
    if session.isNone:
      sendError(Http404, "Session not found.")
    sendJson(Http200, %*{"session": toJson(session.get)})

  get "/api/stats/weekly":
    let maybeUser = currentUser(database, request)
    if maybeUser.isNone:
      sendError(Http401, "Not signed in.")
    sendJson(Http200, toJson(weeklyStats(
      database, maybeUser.get.id, queryInt(request, "project_id")
    )))

  # -- Error pages ---------------------------------------------------------

  error Http404:
    let user = currentUser(database, request)
    resp Http404, notFoundPage(user)

  error Exception:
    stderr.writeLine("[focusbloom] unhandled error: " & exception.msg)
    stderr.writeLine(getStackTrace(exception))
    resp Http500,
      """<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">""" &
      """<meta name="viewport" content="width=device-width, initial-scale=1">""" &
      """<title>Something went wrong — Focusbloom</title>""" &
      """<link rel="stylesheet" href="/app.css"></head><body class="public-page">""" &
      """<main id="main" class="shell"><section class="panel panel-raised notfound">""" &
      """<p class="eyebrow">500</p><h1>Something went wrong on our side.</h1>""" &
      """<p class="lede">The request was not applied. Try again, or head back to the dashboard.</p>""" &
      """<div class="cta-row"><a class="btn btn-primary" href="/dashboard">Dashboard</a></div>""" &
      """</section></main></body></html>"""
