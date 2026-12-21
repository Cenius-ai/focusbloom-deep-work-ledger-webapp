## Server-authoritative focus timer.
##
## The client only ever paints what the server computes: remaining time is
## derived from stored timestamps, so a reload, a paused tab or a poll cannot
## gain focus time. Phase transitions (focus -> short/long break -> idle) are
## decided here, never in JavaScript.

import std/[options, strutils, times]
import db_connector/db_sqlite
import models, timeutil, db, sessions, projects

type
  TimerConflict* = object of CatchableError
    ## A focus block is already running.
  TimerNotRunning* = object of CatchableError
    ## Nothing to pause/resume/interrupt/complete.

proc ensureTimerState*(db: DbConn, userId: int64) =
  let existing = db.scalarInt(
    sql"SELECT COUNT(*) FROM timer_states WHERE user_id = ?", userId
  )
  if existing == 0:
    db.exec(
      sql"INSERT INTO timer_states (user_id, phase, phase_started_at, planned_seconds, active_focus_session_id, updated_at) VALUES (?, 'idle', NULL, NULL, NULL, ?)",
      userId, nowIso()
    )

proc timerState*(db: DbConn, userId: int64): TimerState =
  ensureTimerState(db, userId)
  let row = db.findRow(
    sql"SELECT phase, phase_started_at, planned_seconds, active_focus_session_id FROM timer_states WHERE user_id = ?",
    userId
  )
  if row.len == 0:
    return TimerState(phase: PhaseIdle)
  TimerState(
    phase: row[0],
    phaseStartedAt: row[1],
    plannedSeconds: (if row[2].len == 0: 0 else: parseInt(row[2])),
    activeFocusSessionId: (if row[3].len == 0: 0'i64 else: parseBiggestInt(row[3]))
  )

proc clearToIdle*(db: DbConn, userId: int64) =
  db.exec(
    sql"""UPDATE timer_states
          SET phase = 'idle', phase_started_at = NULL, planned_seconds = NULL,
              active_focus_session_id = NULL, updated_at = ?
          WHERE user_id = ?""",
    nowIso(), userId
  )

proc activeSeconds*(session: FocusSession, nowUnix: int64): int =
  ## Wall-clock seconds the block has actually been running, pause excluded.
  let started = unixSeconds(session.startedAt)
  if started <= 0:
    return 0
  var paused = int64(session.accumulatedPausedSeconds)
  if session.pausedAt.len > 0:
    let pausedAt = unixSeconds(session.pausedAt)
    if pausedAt > 0:
      paused += max(0'i64, nowUnix - pausedAt)
  result = int(max(0'i64, nowUnix - started) - paused)
  if result < 0:
    result = 0

proc snapshot*(db: DbConn, userId: int64): TimerSnapshot =
  let state = timerState(db, userId)
  let nowUnix = getTime().toUnix
  result.phase = state.phase
  result.plannedSeconds = state.plannedSeconds
  result.completedToday = completedTodayCount(db, userId)
  result.blocksUntilLongBreak =
    BlocksPerLongBreak - (result.completedToday mod BlocksPerLongBreak)

  case state.phase
  of PhaseFocus:
    let active = activeSession(db, userId)
    if active.isNone:
      # The phase outlived its session (e.g. deleted row): heal back to idle.
      clearToIdle(db, userId)
      result.phase = PhaseIdle
      result.plannedSeconds = 0
      result.remainingSeconds = 0
    else:
      result.hasSession = true
      result.session = active.get
      result.plannedSeconds = active.get.plannedSeconds
      let elapsed = activeSeconds(active.get, nowUnix)
      result.remainingSeconds = max(0, active.get.plannedSeconds - elapsed)
  of PhaseShortBreak, PhaseLongBreak:
    let started = unixSeconds(state.phaseStartedAt)
    let elapsed = if started > 0: int(max(0'i64, nowUnix - started)) else: 0
    result.remainingSeconds = max(0, state.plannedSeconds - elapsed)
  else:
    result.remainingSeconds = 0
    result.phase = PhaseIdle

proc startFocus*(db: DbConn, userId: int64, mode: string, projectId: int64,
                 note: string): TimerSnapshot =
  if activeSession(db, userId).isSome:
    raise newException(TimerConflict, "A focus block is already running.")
  let planned = modeFocusSeconds(mode)
  let stamp = nowIso()
  var ownedProject = 0'i64
  if projectId > 0:
    let project = getProject(db, userId, projectId)
    if project.isSome and not project.get.archived:
      ownedProject = projectId
  let trimmedNote = note.strip()
  let safeNote = if trimmedNote.len > 140: trimmedNote[0 ..< 140] else: trimmedNote

  if ownedProject > 0:
    db.exec(
      sql"""INSERT INTO focus_sessions
              (user_id, project_id, mode, status, planned_seconds, started_at, created_at, note)
            VALUES (?, ?, ?, 'running', ?, ?, ?, ?)""",
      userId, ownedProject, mode, planned, stamp, stamp, safeNote
    )
  else:
    db.exec(
      sql"""INSERT INTO focus_sessions
              (user_id, project_id, mode, status, planned_seconds, started_at, created_at, note)
            VALUES (?, NULL, ?, 'running', ?, ?, ?, ?)""",
      userId, mode, planned, stamp, stamp, safeNote
    )
  let sessionId = db.lastInsertId()
  db.exec(
    sql"""UPDATE timer_states
          SET phase = 'focus', phase_started_at = ?, planned_seconds = ?,
              active_focus_session_id = ?, updated_at = ?
          WHERE user_id = ?""",
    stamp, planned, sessionId, stamp, userId
  )
  snapshot(db, userId)

proc pauseFocus*(db: DbConn, userId: int64): TimerSnapshot =
  let active = activeSession(db, userId)
  if active.isNone or active.get.status != StatusRunning:
    raise newException(TimerNotRunning, "There is no running focus block to pause.")
  let stamp = nowIso()
  db.exec(
    sql"UPDATE focus_sessions SET status = 'paused', paused_at = ? WHERE id = ? AND user_id = ? AND status = 'running'",
    stamp, active.get.id, userId
  )
  db.exec(sql"UPDATE timer_states SET updated_at = ? WHERE user_id = ?", stamp, userId)
  snapshot(db, userId)

proc resumeFocus*(db: DbConn, userId: int64): TimerSnapshot =
  let active = activeSession(db, userId)
  if active.isNone or active.get.status != StatusPaused:
    raise newException(TimerNotRunning, "There is no paused focus block to resume.")
  let stamp = nowIso()
  var pausedFor = 0'i64
  let pausedAt = unixSeconds(active.get.pausedAt)
  if pausedAt > 0:
    pausedFor = max(0'i64, unixSeconds(stamp) - pausedAt)
  db.exec(
    sql"""UPDATE focus_sessions
          SET status = 'running', paused_at = NULL,
              accumulated_paused_seconds = accumulated_paused_seconds + ?
          WHERE id = ? AND user_id = ?""",
    pausedFor, active.get.id, userId
  )
  db.exec(sql"UPDATE timer_states SET updated_at = ? WHERE user_id = ?", stamp, userId)
  snapshot(db, userId)

proc interruptFocus*(db: DbConn, userId: int64): TimerSnapshot =
  let active = activeSession(db, userId)
  if active.isNone:
    raise newException(TimerNotRunning, "Start a focus block before logging an interruption.")
  db.exec(
    sql"""UPDATE focus_sessions
          SET interruption_count = interruption_count + 1
          WHERE id = ? AND user_id = ? AND status IN ('running', 'paused')""",
    active.get.id, userId
  )
  snapshot(db, userId)

proc completeFocus*(db: DbConn, userId: int64): TimerSnapshot =
  let active = activeSession(db, userId)
  if active.isNone:
    raise newException(TimerNotRunning, "There is no focus block to complete.")
  let session = active.get
  let nowUnix = getTime().toUnix
  let focused = min(session.plannedSeconds, activeSeconds(session, nowUnix))
  let stamp = nowIso()
  db.exec(
    sql"""UPDATE focus_sessions
          SET status = 'completed', ended_at = ?, paused_at = NULL, focused_seconds = ?
          WHERE id = ? AND user_id = ?""",
    stamp, focused, session.id, userId
  )

  # Long-break eligibility is derived from the stored day count, never from
  # client state, so it survives reloads and page reloads mid-break.
  let completedToday = completedTodayCount(db, userId)
  let longBreak = completedToday > 0 and completedToday mod BlocksPerLongBreak == 0
  let breakSeconds =
    if longBreak: LongBreakSeconds else: modeShortBreakSeconds(session.mode)
  let phase = if longBreak: PhaseLongBreak else: PhaseShortBreak
  db.exec(
    sql"""UPDATE timer_states
          SET phase = ?, phase_started_at = ?, planned_seconds = ?,
              active_focus_session_id = NULL, updated_at = ?
          WHERE user_id = ?""",
    phase, stamp, breakSeconds, stamp, userId
  )
  snapshot(db, userId)

proc advanceTimer*(db: DbConn, userId: int64): TimerSnapshot =
  let state = timerState(db, userId)
  if state.phase == PhaseFocus:
    raise newException(TimerConflict, "Complete or pause the focus block first.")
  if state.phase.isBreak:
    clearToIdle(db, userId)
  snapshot(db, userId)
