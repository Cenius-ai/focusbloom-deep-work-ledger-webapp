## Focusbloom test suite.
##
## Two layers:
##   1. in-process unit checks for password hashing, validation and seed
##      idempotency (each against a throwaway SQLite file);
##   2. a full HTTP walk-through of the running binary: auth, project CRUD,
##      the focus timer (pause/resume/interrupt/complete/long break), the
##      ledger, the weekly chart and cross-user access control.
##
## Run with: nimble test

import std/[os, osproc, strutils, json, times, httpclient, tables, options, strtabs,
            net, math]
import db, seed, auth, models, timeutil, projects, config

# ---------------------------------------------------------------------------
# tiny assertion helpers
# ---------------------------------------------------------------------------

var checks = 0
var failures = 0

proc check(condition: bool, label: string) =
  inc checks
  if condition:
    echo "ok   " & label
  else:
    echo "FAIL " & label
    inc failures

proc checkEq[T](actual, expected: T, label: string) =
  inc checks
  if actual == expected:
    echo "ok   " & label
  else:
    echo "FAIL " & label & " — expected " & $expected & ", got " & $actual
    inc failures

proc section(title: string) =
  echo ""
  echo "-- " & title

# ---------------------------------------------------------------------------
# unit: passwords and validation
# ---------------------------------------------------------------------------

proc testPasswords() =
  section("password hashing")
  let stored = hashPassword("cenius")
  check(stored.startsWith("pbkdf2_sha256$"), "hash carries the PBKDF2 scheme prefix")
  check(not stored.contains("cenius"), "hash does not contain the plaintext")
  check(verifyPassword("cenius", stored), "correct password verifies")
  check(not verifyPassword("ceniuS", stored), "wrong password is rejected")
  check(not verifyPassword("cenius", "pbkdf2_sha256$1000$00$00"), "corrupt hash is rejected")
  let second = hashPassword("cenius")
  check(stored != second, "each hash uses a fresh salt")

  section("boundary validation")
  check(validEmail("cenius@cenius.ai"), "valid email accepted")
  check(not validEmail("cenius.ai"), "email without @ rejected")
  check(not validEmail("a@b"), "email without a domain suffix rejected")
  check(passwordProblem("short") .len > 0, "short password rejected")
  check(passwordProblem("longenough1").len == 0, "letters+digit password accepted")
  check(projectNameProblem("").len > 0, "empty project name rejected")
  check(projectNameProblem("Thesis").len == 0, "normal project name accepted")
  check(isValidColor("#bd9121"), "palette colour accepted")
  check(not isValidColor("gold"), "non-hex colour rejected")

# ---------------------------------------------------------------------------
# unit: seed idempotency
# ---------------------------------------------------------------------------

proc testSeedIdempotency() =
  section("seed idempotency")
  let path = getTempDir() / ("focusbloom-seed-" & $getCurrentProcessId() & ".db")
  for suffix in ["", "-wal", "-shm"]:
    if fileExists(path & suffix):
      removeFile(path & suffix)
  let database = initDatabase(path)
  checkEq(journalMode(database), "wal", "database uses WAL journaling")
  check(foreignKeysEnabled(database), "foreign keys are enforced")

  let first = seedDemo(database)
  check(first.createdUser, "first seed creates the demo account")
  check(first.projectCount >= 4, "seed creates the demo projects")
  let sessionsAfterFirst = first.sessionCount
  check(sessionsAfterFirst >= 12, "seed creates the demo sessions")

  let second = seedDemo(database)
  check(not second.createdUser, "second seed finds the existing demo account")
  checkEq(second.projectCount, first.projectCount, "second seed adds no projects")
  checkEq(second.sessionCount, sessionsAfterFirst, "second seed adds no sessions")

  let user = findUserByEmail(database, DemoEmail)
  check(user.isSome, "demo account exists after seeding")
  if user.isSome:
    let stored = database.getValue(
      sql"SELECT password_hash FROM users WHERE id = ?", user.get.id
    )
    check(verifyPassword(DemoPassword, stored), "demo password verifies through the auth path")
  database.close()
  for suffix in ["", "-wal", "-shm"]:
    if fileExists(path & suffix):
      removeFile(path & suffix)

# ---------------------------------------------------------------------------
# HTTP harness
# ---------------------------------------------------------------------------

type
  Client = ref object
    http: HttpClient
    base: string
    cookie: string

  Reply = object
    code: int
    body: string
    headers: HttpHeaders

proc newClient(base: string): Client =
  Client(http: newHttpClient(maxRedirects = 0, timeout = 20000), base: base, cookie: "")

proc captureCookie(client: Client, response: Response) =
  let rawCookie = $response.headers.getOrDefault("Set-Cookie")
  if rawCookie.contains(SessionCookieName & "="):
    let start = rawCookie.find(SessionCookieName & "=")
    var stop = rawCookie.find(';', start)
    if stop < 0:
      stop = rawCookie.len
    client.cookie = rawCookie[start ..< stop]

proc submit(client: Client, httpMethod: HttpMethod, path, body, contentType: string,
            extraHeaders: openArray[(string, string)] = []): Reply =
  var headers = newHttpHeaders()
  headers["Accept"] = "application/json"
  headers["Content-Type"] = contentType
  if client.cookie.len > 0:
    headers["Cookie"] = client.cookie
  for (name, value) in extraHeaders:
    headers[name] = value
  let response = client.http.request(
    client.base & path, httpMethod = httpMethod, body = body, headers = headers
  )
  client.captureCookie(response)
  Reply(code: response.code.int, body: response.body, headers: response.headers)

proc call(client: Client, httpMethod: HttpMethod, path: string,
          payload: JsonNode = nil): Reply =
  let body =
    if httpMethod == HttpGet: ""
    elif payload.isNil: "{}"
    else: $payload
  client.submit(httpMethod, path, body, "application/json")

proc formPost(client: Client, path, body: string): Reply =
  client.submit(HttpPost, path, body, "application/x-www-form-urlencoded")

proc get(client: Client, path: string): Reply = client.call(HttpGet, path)
proc post(client: Client, path: string, payload: JsonNode = nil): Reply =
  client.call(HttpPost, path, payload)
proc patch(client: Client, path: string, payload: JsonNode): Reply =
  client.call(HttpPatch, path, payload)
proc del(client: Client, path: string): Reply = client.call(HttpDelete, path)

proc json(reply: Reply): JsonNode =
  try:
    parseJson(reply.body)
  except JsonParsingError, ValueError:
    newJNull()

proc sessionIdOf(reply: Reply): int64 =
  let body = reply.json()
  if body.kind == JObject and body.hasKey("session") and body["session"].kind == JObject:
    return body["session"]["id"].getInt()
  0'i64

# ---------------------------------------------------------------------------
# HTTP: auth
# ---------------------------------------------------------------------------

proc testAuth(base: string) =
  section("authentication over HTTP")
  let anonymous = newClient(base)

  let landing = anonymous.get("/")
  checkEq(landing.code, 200, "GET / renders the landing page")
  check(landing.body.contains("Deep work you can account for"), "landing page carries the product promise")
  check(landing.body.contains("cenius@cenius.ai") and landing.body.contains("cenius"), "landing page shows the demo credentials")

  let guarded = anonymous.get("/dashboard")
  checkEq(guarded.code, 303, "GET /dashboard redirects when signed out")
  let location = $guarded.headers.getOrDefault("Location")
  check(location.contains("/login"), "signed-out dashboard redirects to the login page")

  let wrong = anonymous.post("/api/auth/login", %*{"email": DemoEmail, "password": "***REDACTED-SECRET***"})
  checkEq(wrong.code, 401, "wrong password is rejected with 401")
  let wrongBody = wrong.json()
  checkEq(wrongBody["error"].getStr(), "Email or password is incorrect.", "wrong password message is generic")
  check(not wrong.body.toLowerAscii.contains("no account"), "wrong password does not reveal account existence")

  let demo = newClient(base)
  let login = demo.post("/api/auth/login", %*{"email": DemoEmail, "password": DemoPassword})
  checkEq(login.code, 200, "demo credentials sign in")
  check(demo.cookie.contains(SessionCookieName & "="), "login sets the session cookie")
  let loginBody = login.json()
  checkEq(loginBody["user"]["email"].getStr(), DemoEmail, "login returns the signed-in user")

  let me = demo.get("/api/auth/me")
  checkEq(me.code, 200, "GET /api/auth/me answers for the session")
  checkEq(me.json()["user"]["email"].getStr(), DemoEmail, "/api/auth/me returns the demo user")

  let dashboard = demo.get("/dashboard")
  checkEq(dashboard.code, 200, "dashboard renders for the demo user")
  check(dashboard.body.contains("Focus timer"), "dashboard contains the timer panel")
  check(dashboard.body.contains("Thesis"), "dashboard shows seeded project names")
  check(dashboard.body.contains("data-chart-plot"), "dashboard contains the weekly chart")

  let css = demo.get("/app.css")
  checkEq(css.code, 200, "stylesheet is served locally")
  let cssType = $css.headers.getOrDefault("Content-Type")
  check(cssType.contains("text/css"), "stylesheet is served as text/css")
  let js = demo.get("/app.js")
  checkEq(js.code, 200, "application JavaScript is served locally")
  let font = demo.get("/fonts/inter.woff2")
  checkEq(font.code, 200, "self-hosted font is served")

  let formClient = newClient(base)
  let formLogin = formClient.formPost("/login", "email=" & DemoEmail & "&password=" & DemoPassword)
  checkEq(formLogin.code, 303, "the login form posts without JavaScript")
  let formLocation = $formLogin.headers.getOrDefault("Location")
  check(formLocation.contains("/dashboard"), "the form login redirects to the dashboard")
  check(formClient.cookie.contains(SessionCookieName & "="), "the form login sets the session cookie")

  let badForm = newClient(base)
  let badFormReply = badForm.formPost("/login", "email=" & DemoEmail & "&password=wrong")
  checkEq(badFormReply.code, 401, "a bad form login is rejected")
  check(badFormReply.body.contains("Email or password is incorrect."),
        "a bad form login re-renders the error on the card")

  let logout = demo.post("/api/auth/logout", %*{})
  checkEq(logout.code, 200, "logout succeeds")
  let afterLogout = demo.call(HttpGet, "/api/auth/me")
  checkEq(afterLogout.code, 401, "the old session cookie is rejected after logout")

# ---------------------------------------------------------------------------
# HTTP: projects
# ---------------------------------------------------------------------------

proc testProjects(client: Client) =
  section("project CRUD")
  let list = client.get("/api/projects")
  checkEq(list.code, 200, "GET /api/projects lists projects")
  check(list.json()["projects"].len >= 4, "seeded projects are listed")

  let created = client.post("/api/projects", %*{"name": "Fixture project", "color": "#0072B2"})
  checkEq(created.code, 201, "POST /api/projects creates a project")
  let projectId = created.json()["project"]["id"].getInt()
  check(projectId > 0, "created project has an id")

  let duplicate = client.post("/api/projects", %*{"name": "Fixture project", "color": "#0072B2"})
  checkEq(duplicate.code, 409, "duplicate project name is rejected")

  let emptyName = client.post("/api/projects", %*{"name": "   ", "color": "#0072B2"})
  checkEq(emptyName.code, 400, "blank project name is rejected")

  let badColor = client.post("/api/projects", %*{"name": "Colour test", "color": "gold"})
  checkEq(badColor.code, 400, "non-hex colour is rejected")

  let renamed = client.patch("/api/projects/" & $projectId, %*{"name": "Fixture renamed", "color": "#009E73"})
  checkEq(renamed.code, 200, "PATCH updates a project")
  checkEq(renamed.json()["project"]["name"].getStr(), "Fixture renamed", "renamed project is returned")

  let archived = client.patch("/api/projects/" & $projectId, %*{"archived": true})
  checkEq(archived.code, 200, "PATCH archives a project")
  check(archived.json()["project"]["archived"].getBool(), "project is archived")

  let html = client.get("/projects")
  checkEq(html.code, 200, "projects page renders")
  check(html.body.contains("Fixture renamed"), "projects page lists the project")

proc testEscaping(base: string, client: Client) =
  section("output escaping")
  let payload = "<script>alert(1)</script>"
  let created = client.post("/api/projects", %*{"name": payload, "color": "#bd9121"})
  checkEq(created.code, 201, "project with markup in the name is stored")
  let page = client.get("/projects")
  check(page.body.contains("&lt;script&gt;"), "project name is HTML-escaped on the page")
  check(not page.body.contains(payload), "raw script tag never reaches the page")
  let projectId = created.json()["project"]["id"].getInt()
  discard client.del("/api/projects/" & $projectId)

# ---------------------------------------------------------------------------
# HTTP: timer
# ---------------------------------------------------------------------------

proc testTimer(base: string) =
  section("focus timer")
  let client = newClient(base)
  let signup = client.post("/api/auth/signup", %*{
    "display_name": "Timer Tester",
    "email": "timer-" & $getCurrentProcessId() & "@example.com",
    "password": "focusbloom123"
  })
  checkEq(signup.code, 200, "signup creates an account and a session")

  let idle = client.get("/api/timer")
  checkEq(idle.code, 200, "GET /api/timer answers")
  checkEq(idle.json()["phase"].getStr(), "idle", "a new account starts idle")

  let start = client.post("/api/timer/start", %*{"mode": "25_5", "note": "first block"})
  checkEq(start.code, 200, "start begins a focus block")
  let startBody = start.json()
  checkEq(startBody["phase"].getStr(), "focus", "phase becomes focus")
  checkEq(startBody["planned_seconds"].getInt(), 1500, "25/5 plans 25 minutes")
  check(startBody["session"]["status"].getStr() == "running", "session is running")

  let duplicate = client.post("/api/timer/start", %*{"mode": "50_10"})
  checkEq(duplicate.code, 409, "a second concurrent block is rejected")

  let paused = client.post("/api/timer/pause", %*{})
  checkEq(paused.code, 200, "pause succeeds")
  checkEq(paused.json()["session"]["status"].getStr(), "paused", "session is paused")
  let pausedRemaining = paused.json()["remaining_seconds"].getInt()
  sleep(1200)
  let stillPaused = client.get("/api/timer")
  checkEq(stillPaused.json()["remaining_seconds"].getInt(), pausedRemaining,
          "remaining time is frozen while paused")

  let interrupt1 = client.post("/api/timer/interrupt", %*{})
  checkEq(interrupt1.code, 200, "interrupt is accepted while paused")
  let interrupt2 = client.post("/api/timer/interrupt", %*{})
  checkEq(interrupt2.json()["session"]["interruption_count"].getInt(), 2,
          "interruptions accumulate on the stored session")

  let resumed = client.post("/api/timer/resume", %*{})
  checkEq(resumed.code, 200, "resume succeeds")
  checkEq(resumed.json()["session"]["status"].getStr(), "running", "session is running again")
  check(resumed.json()["session"]["accumulated_paused_seconds"].getInt() >= 1,
        "paused time is accumulated on resume")

  let completed = client.post("/api/timer/complete", %*{})
  checkEq(completed.code, 200, "complete finishes the block")
  let completedBody = completed.json()
  check(completedBody["phase"].getStr() == "short_break" or
        completedBody["phase"].getStr() == "long_break",
        "a break phase starts after completing a block")
  checkEq(completedBody["planned_seconds"].getInt(),
          if completedBody["phase"].getStr() == "long_break": 1200 else: 300,
          "break length matches the phase")

  let ledger = client.get("/api/sessions?limit=1")
  let newest = ledger.json()["sessions"][0]
  let newestId = newest["id"].getInt()
  checkEq(newest["status"].getStr(), "completed", "ledger stores the block as completed")
  checkEq(newest["interruption_count"].getInt(), 2, "ledger keeps the stored interruption count")
  checkEq(newest["note"].getStr(), "first block", "ledger keeps the note")

  let advanced = client.post("/api/timer/advance", %*{})
  checkEq(advanced.json()["phase"].getStr(), "idle", "advancing a break returns to idle")

  # Four more blocks: a long break must follow every fourth completed block.
  var sawLongBreak = false
  for index in 0 ..< 4:
    let started = client.post("/api/timer/start", %*{"mode": "50_10"})
    checkEq(started.json()["planned_seconds"].getInt(), 3000, "50/10 plans 50 minutes")
    let finished = client.post("/api/timer/complete", %*{})
    let snapshot = finished.json()
    let completedToday = snapshot["completed_today"].getInt()
    let expectedPhase = if completedToday mod 4 == 0: "long_break" else: "short_break"
    checkEq(snapshot["phase"].getStr(), expectedPhase,
            "block " & $completedToday & " today starts the " & expectedPhase & " phase")
    if expectedPhase == "long_break":
      sawLongBreak = true
      checkEq(snapshot["planned_seconds"].getInt(), 1200, "the long break lasts 20 minutes")
    discard client.post("/api/timer/advance", %*{})
  check(sawLongBreak, "a long break was reached after four completed blocks")

  let reloaded = client.get("/api/timer")
  checkEq(reloaded.json()["phase"].getStr(), "idle", "the timer is idle after advancing")
  check(newestId > 0, "the completed block was stored with an id")

# ---------------------------------------------------------------------------
# HTTP: ledger, chart, ownership
# ---------------------------------------------------------------------------

proc testLedgerAndChart(base: string, client: Client) =
  section("ledger and weekly chart")
  let all = client.get("/api/sessions?limit=500")
  checkEq(all.code, 200, "GET /api/sessions answers")
  let rows = all.json()["sessions"]
  check(rows.len >= 12, "seeded ledger rows are present")
  check(all.json()["total_focused_seconds"].getInt() > 0, "ledger totals focused seconds")

  var descending = true
  for index in 1 ..< rows.len:
    if rows[index - 1]["started_at"].getStr() < rows[index]["started_at"].getStr():
      descending = false
  check(descending, "ledger is reverse chronological")

  let stats = client.get("/api/stats/weekly")
  checkEq(stats.code, 200, "GET /api/stats/weekly answers")
  let days = stats.json()["days"]
  checkEq(days.len, 7, "the chart has seven days")
  var sum = 0
  for day in days:
    sum += day["minutes"].getInt()
  checkEq(sum, stats.json()["total_minutes"].getInt(), "chart totals equal the sum of the days")
  check(stats.json()["total_minutes"].getInt() > 0, "seeded week has deep-work minutes")

  let projects = client.get("/api/projects").json()["projects"]
  var filteredMinutes = 0
  var projectWithSessions = 0
  for project in projects:
    if project["session_count"].getInt() > 0 and project["archived"].getBool() == false:
      projectWithSessions = project["id"].getInt()
      break
  if projectWithSessions > 0:
    let filtered = client.get("/api/stats/weekly?project_id=" & $projectWithSessions)
    filteredMinutes = filtered.json()["total_minutes"].getInt()
    var onlyThatProject = true
    for day in filtered.json()["days"]:
      if day["minutes"].getInt() < 0:
        onlyThatProject = false
    check(onlyThatProject, "project filter returns a valid day series")
    check(filteredMinutes <= stats.json()["total_minutes"].getInt(),
          "project filter narrows the weekly total")

    let projectRows = client.get("/api/sessions?limit=200&project_id=" & $projectWithSessions)
    var everyRowTagged = true
    for row in projectRows.json()["sessions"]:
      if row["project"].kind != JObject or row["project"]["id"].getInt() != projectWithSessions:
        everyRowTagged = false
    check(everyRowTagged, "ledger filter returns only that project's blocks")

  let today = localDateToday()
  let ranged = client.get("/api/sessions?from=" & today & "&to=" & today)
  checkEq(ranged.code, 200, "date range filter answers")
  check(ranged.json()["sessions"].len >= 1, "date range keeps today's blocks")

  let demoSessionId = rows[0]["id"].getInt()
  let detail = client.get("/sessions/" & $demoSessionId)
  checkEq(detail.code, 200, "session detail page renders")
  check(detail.body.contains("Time accounting"), "session detail shows the time accounting panel")

  section("cross-user access control")
  let intruder = newClient(base)
  let signup = intruder.post("/api/auth/signup", %*{
    "display_name": "Intruder",
    "email": "intruder-" & $getCurrentProcessId() & "@example.com",
    "password": "focusbloom123"
  })
  checkEq(signup.code, 200, "second account signs up")

  let outsiderLedger = intruder.get("/api/sessions")
  checkEq(outsiderLedger.json()["sessions"].len, 0, "a new account sees an empty ledger")

  let stolenSession = intruder.get("/api/sessions/" & $demoSessionId)
  checkEq(stolenSession.code, 404, "another user's session returns 404")

  let demoProjects = client.get("/api/projects").json()["projects"]
  let victimProject = demoProjects[0]["id"].getInt()
  let stolenUpdate = intruder.patch("/api/projects/" & $victimProject, %*{"name": "Hijacked"})
  checkEq(stolenUpdate.code, 404, "another user's project cannot be updated")
  let stolenDelete = intruder.del("/api/projects/" & $victimProject)
  checkEq(stolenDelete.code, 404, "another user's project cannot be deleted")

  let stillThere = client.get("/api/projects")
  var intact = false
  for project in stillThere.json()["projects"]:
    if project["id"].getInt() == victimProject and project["name"].getStr() != "Hijacked":
      intact = true
  check(intact, "the victim's project is unchanged after the attempt")

proc testDeleteKeepsSessions(client: Client) =
  section("deleting a project keeps its blocks")
  let created = client.post("/api/projects", %*{"name": "Temporary tag", "color": "#CC79A7"})
  let projectId = created.json()["project"]["id"].getInt()
  discard client.post("/api/timer/start", %*{"mode": "25_5", "project_id": projectId})
  let completed = client.post("/api/timer/complete", %*{})
  checkEq(completed.code, 200, "a block tagged to the project completes")
  let sessionId = client.get("/api/sessions?limit=1").json()["sessions"][0]["id"].getInt()
  let before = client.get("/api/sessions/" & $sessionId).json()["session"]
  checkEq(before["project"]["id"].getInt(), projectId, "the block is tagged with the project")
  let focusedBefore = before["focused_seconds"].getInt()

  let removed = client.del("/api/projects/" & $projectId)
  checkEq(removed.code, 200, "the project is deleted")

  let after = client.get("/api/sessions/" & $sessionId).json()["session"]
  checkEq(after["project"].kind, JNull, "the block is now Unassigned")
  checkEq(after["focused_seconds"].getInt(), focusedBefore, "focused minutes survive the delete")
  let page = client.get("/sessions")
  checkEq(page.code, 200, "ledger page still renders after the delete")
  check(page.body.contains("Unassigned"), "the ledger labels the block Unassigned")

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

proc waitForServer(base: string, deadlineSeconds = 40.0): bool =
  let deadline = epochTime() + deadlineSeconds
  while epochTime() < deadline:
    try:
      let probe = newHttpClient(maxRedirects = 0, timeout = 1500)
      let response = probe.get(base & "/health")
      probe.close()
      if response.code.int == 200:
        return true
    except CatchableError:
      discard
    sleep(200)
  false

proc main() =
  testPasswords()
  testSeedIdempotency()

  section("booting the app")
  let projectRoot = getCurrentDir()
  let binary = projectRoot / "focusbloom"
  doAssert fileExists(binary), "build the app first: nimble build -y"

  let port = 5777 + int(getCurrentProcessId() mod 500)
  let base = "http://127.0.0.1:" & $port
  let dbPath = projectRoot / "tests" / ("e2e-" & $getCurrentProcessId() & ".db")
  for suffix in ["", "-wal", "-shm"]:
    if fileExists(dbPath & suffix):
      removeFile(dbPath & suffix)

  var environment = newStringTable(modeCaseSensitive)
  for key, value in envPairs():
    environment[key] = value
  environment["PORT"] = $port
  environment["FOCUSBLOOM_DB"] = dbPath

  let server = startProcess(
    binary, workingDir = projectRoot, env = environment,
    options = {poUsePath, poParentStreams}
  )

  let ready = waitForServer(base)
  check(ready, "the server answers /health on port " & $port)

  if ready:
    testAuth(base)

    let demo = newClient(base)
    discard demo.post("/api/auth/login", %*{"email": DemoEmail, "password": DemoPassword})
    testProjects(demo)
    testEscaping(base, demo)
    testTimer(base)
    testLedgerAndChart(base, demo)
    testDeleteKeepsSessions(demo)

  terminate(server)
  discard waitForExit(server, 5000)
  close(server)
  for suffix in ["", "-wal", "-shm"]:
    if fileExists(dbPath & suffix):
      removeFile(dbPath & suffix)

  echo ""
  echo $checks & " checks, " & $failures & " failures"
  if failures > 0:
    quit(1)

main()
