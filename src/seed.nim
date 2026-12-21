## Idempotent demo seed.
##
## Runs on the normal boot path and from `./seed.sh`. Everything is
## check-before-insert: re-running never duplicates a project or a session, and
## the demo account is hashed through the same PBKDF2 path the login verifies.

import std/[options, strutils, tables, times]
import db_connector/db_sqlite
import config, models, timeutil, db, auth, timer

type
  SeedSummary* = object
    createdUser*: bool
    projectCount*: int
    sessionCount*: int

  SeedSession = tuple
    dayOffset: int
    hour: int
    minute: int
    project: string
    mode: string
    focused: int
    interrupts: int
    note: string

const SeedProjects = [
  (name: "Thesis — chapter 3", color: "#bd9121", archived: false),
  (name: "Client: Northwind audit", color: "#0072B2", archived: false),
  (name: "Focusbloom (open source)", color: "#D55E00", archived: false),
  (name: "Reading: distributed systems", color: "#009E73", archived: false),
  (name: "Inbox & admin", color: "#CC79A7", archived: true)
]

const SeedSessions = [
  (dayOffset: -13, hour: 9, minute: 20, project: "Thesis — chapter 3",
   mode: Mode25, focused: 1320, interrupts: 4,
   note: "Restructured the introduction"),
  (dayOffset: -13, hour: 14, minute: 5, project: "Client: Northwind audit",
   mode: Mode25, focused: 1180, interrupts: 6,
   note: "First pass over the trial balance"),
  (dayOffset: -12, hour: 10, minute: 0, project: "Reading: distributed systems",
   mode: Mode25, focused: 1490, interrupts: 1, note: "Time and clocks in distributed systems"),
  (dayOffset: -12, hour: 15, minute: 40, project: "Thesis — chapter 3",
   mode: Mode25, focused: 1260, interrupts: 3, note: "Notes on the evaluation criteria"),
  (dayOffset: -11, hour: 9, minute: 40, project: "Focusbloom (open source)",
   mode: Mode50, focused: 2380, interrupts: 5, note: "Sketching the timer state machine"),
  (dayOffset: -11, hour: 13, minute: 30, project: "Client: Northwind audit",
   mode: Mode25, focused: 1400, interrupts: 2, note: "Sampling procedure write-up"),
  (dayOffset: -10, hour: 8, minute: 55, project: "Thesis — chapter 3",
   mode: Mode25, focused: 1450, interrupts: 2, note: "Redrew the system diagram"),
  (dayOffset: -9, hour: 11, minute: 10, project: "Reading: distributed systems",
   mode: Mode50, focused: 2650, interrupts: 4, note: "Chapter 5, replication"),
  (dayOffset: -9, hour: 16, minute: 0, project: "Client: Northwind audit",
   mode: Mode25, focused: 1290, interrupts: 5, note: "Exception list for the controller"),
  (dayOffset: -8, hour: 9, minute: 30, project: "Focusbloom (open source)",
   mode: Mode25, focused: 1440, interrupts: 1, note: "SQLite schema and migrations"),
  (dayOffset: -8, hour: 14, minute: 20, project: "Thesis — chapter 3",
   mode: Mode50, focused: 2210, interrupts: 6, note: "Draft of the method section"),
  (dayOffset: -7, hour: 9, minute: 5, project: "Client: Northwind audit",
   mode: Mode25, focused: 1380, interrupts: 3, note: "Meeting prep notes"),
  (dayOffset: -7, hour: 13, minute: 45, project: "Reading: distributed systems",
   mode: Mode25, focused: 1470, interrupts: 0, note: "Linearizability examples"),
  (dayOffset: -6, hour: 9, minute: 10, project: "Thesis — chapter 3",
   mode: Mode50, focused: 2880, interrupts: 3,
   note: "Rewrote the literature review section"),
  (dayOffset: -6, hour: 11, minute: 0, project: "Reading: distributed systems",
   mode: Mode25, focused: 1490, interrupts: 1, note: "Raft paper, sections 1-4"),
  (dayOffset: -6, hour: 15, minute: 30, project: "Client: Northwind audit",
   mode: Mode25, focused: 1350, interrupts: 4,
   note: "Sampled invoices for the audit trail"),
  (dayOffset: -5, hour: 8, minute: 45, project: "Focusbloom (open source)",
   mode: Mode50, focused: 2950, interrupts: 0, note: "Timer state machine"),
  (dayOffset: -5, hour: 10, minute: 15, project: "Thesis — chapter 3",
   mode: Mode25, focused: 1420, interrupts: 2, note: "Figure 3.2 annotations"),
  (dayOffset: -5, hour: 14, minute: 0, project: "Client: Northwind audit",
   mode: Mode50, focused: 2760, interrupts: 5,
   note: "Reconciled the Q2 ledger export"),
  (dayOffset: -4, hour: 9, minute: 0, project: "Reading: distributed systems",
   mode: Mode25, focused: 1500, interrupts: 0,
   note: "Consistency models cheat sheet"),
  (dayOffset: -4, hour: 13, minute: 20, project: "Thesis — chapter 3",
   mode: Mode50, focused: 2890, interrupts: 2, note: "Draft of section 3.4"),
  (dayOffset: -4, hour: 16, minute: 40, project: "",
   mode: Mode25, focused: 1400, interrupts: 2,
   note: "Unsorted notes and reading queue"),
  (dayOffset: -3, hour: 8, minute: 30, project: "Focusbloom (open source)",
   mode: Mode25, focused: 1470, interrupts: 1,
   note: "Weekly chart aggregation"),
  (dayOffset: -3, hour: 10, minute: 0, project: "Client: Northwind audit",
   mode: Mode25, focused: 1250, interrupts: 6,
   note: "Follow-up questions for the controller"),
  (dayOffset: -3, hour: 16, minute: 10, project: "Reading: distributed systems",
   mode: Mode50, focused: 2400, interrupts: 3, note: "Chapter 6 exercises"),
  (dayOffset: -2, hour: 9, minute: 5, project: "Thesis — chapter 3",
   mode: Mode50, focused: 3000, interrupts: 0,
   note: "Full 50 minutes on the methods section"),
  (dayOffset: -2, hour: 11, minute: 30, project: "Focusbloom (open source)",
   mode: Mode25, focused: 1480, interrupts: 2, note: "Project archive flow"),
  (dayOffset: -2, hour: 14, minute: 45, project: "Client: Northwind audit",
   mode: Mode50, focused: 2700, interrupts: 4,
   note: "Variance analysis, months 1-3"),
  (dayOffset: -1, hour: 8, minute: 40, project: "Reading: distributed systems",
   mode: Mode25, focused: 1495, interrupts: 0, note: "Quorum replication notes"),
  (dayOffset: -1, hour: 10, minute: 20, project: "Thesis — chapter 3",
   mode: Mode25, focused: 1330, interrupts: 3,
   note: "Feedback from the supervisor meeting"),
  (dayOffset: -1, hour: 15, minute: 0, project: "Focusbloom (open source)",
   mode: Mode50, focused: 2850, interrupts: 1, note: "Seed script and README"),
  (dayOffset: 0, hour: 8, minute: 50, project: "Thesis — chapter 3",
   mode: Mode25, focused: 1490, interrupts: 1, note: "Tightened the abstract"),
  (dayOffset: 0, hour: 10, minute: 30, project: "Client: Northwind audit",
   mode: Mode50, focused: 2960, interrupts: 2,
   note: "Prepared the audit kickoff deck")
]

proc ensureDemoUser(db: DbConn): tuple[id: int64, created: bool] =
  let existing = findUserByEmail(db, DemoEmail)
  if existing.isSome:
    return (id: existing.get.id, created: false)
  let id = createUser(db, DemoEmail, DemoDisplayName, hashPassword(DemoPassword))
  (id: id, created: true)

proc ensureProjects(db: DbConn, userId: int64): Table[string, int64] =
  result = initTable[string, int64]()
  for project in SeedProjects:
    let row = db.findRow(
      sql"SELECT id FROM projects WHERE user_id = ? AND name = ?", userId, project.name
    )
    if row.len > 0:
      result[project.name] = parseBiggestInt(row[0])
      continue
    let stamp = nowIso()
    db.exec(
      sql"INSERT INTO projects (user_id, name, color, archived, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)",
      userId, project.name, project.color, (if project.archived: 1 else: 0),
      stamp, stamp
    )
    result[project.name] = db.lastInsertId()

proc insertSeedSessions(db: DbConn, userId: int64,
                        projectIds: Table[string, int64]) =
  for item in SeedSessions:
    let startedAt = isoAtLocal(item.dayOffset, item.hour, item.minute)
    let endedAt = toIso(parseIso(startedAt) + initTimeInterval(seconds = item.focused))
    let planned = modeFocusSeconds(item.mode)
    var projectId = 0'i64
    if item.project.len > 0 and projectIds.hasKey(item.project):
      projectId = projectIds[item.project]
    if projectId > 0:
      db.exec(
        sql"""INSERT INTO focus_sessions
                (user_id, project_id, mode, status, planned_seconds, started_at, ended_at,
                 accumulated_paused_seconds, focused_seconds, interruption_count, note, created_at)
              VALUES (?, ?, ?, 'completed', ?, ?, ?, 0, ?, ?, ?, ?)""",
        userId, projectId, item.mode, planned, startedAt, endedAt,
        item.focused, item.interrupts, item.note, startedAt
      )
    else:
      db.exec(
        sql"""INSERT INTO focus_sessions
                (user_id, project_id, mode, status, planned_seconds, started_at, ended_at,
                 accumulated_paused_seconds, focused_seconds, interruption_count, note, created_at)
              VALUES (?, NULL, ?, 'completed', ?, ?, ?, 0, ?, ?, ?, ?)""",
        userId, item.mode, planned, startedAt, endedAt,
        item.focused, item.interrupts, item.note, startedAt
      )

proc seedDemo*(db: DbConn): SeedSummary =
  let demo = ensureDemoUser(db)
  result.createdUser = demo.created
  ensureTimerState(db, demo.id)
  let projectIds = ensureProjects(db, demo.id)
  result.projectCount = projectIds.len
  let existingSessions = db.scalarInt(
    sql"SELECT COUNT(*) FROM focus_sessions WHERE user_id = ?", demo.id
  )
  if existingSessions == 0:
    insertSeedSessions(db, demo.id, projectIds)
  result.sessionCount = int(db.scalarInt(
    sql"SELECT COUNT(*) FROM focus_sessions WHERE user_id = ?", demo.id
  ))
