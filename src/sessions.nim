## Session ledger queries and the weekly deep-work aggregation.

import std/[strutils, options, math]
import db_connector/db_sqlite
import models, timeutil, db

const SessionColumns = """
    s.id, s.project_id, COALESCE(p.name, '') AS project_name,
    COALESCE(p.color, '') AS project_color, s.mode, s.status,
    s.planned_seconds, s.started_at, COALESCE(s.ended_at, '') AS ended_at,
    COALESCE(s.paused_at, '') AS paused_at, s.accumulated_paused_seconds,
    COALESCE(s.focused_seconds, 0) AS focused_seconds, s.interruption_count,
    COALESCE(s.note, '') AS note
  FROM focus_sessions s
  LEFT JOIN projects p ON p.id = s.project_id
"""

proc toFocusSession*(row: Row): FocusSession =
  FocusSession(
    id: parseBiggestInt(row[0]),
    projectId: (if row[1].len == 0: 0'i64 else: parseBiggestInt(row[1])),
    projectName: row[2],
    projectColor: row[3],
    mode: row[4],
    status: row[5],
    plannedSeconds: parseInt(row[6]),
    startedAt: row[7],
    endedAt: row[8],
    pausedAt: row[9],
    accumulatedPausedSeconds: parseInt(row[10]),
    focusedSeconds: parseInt(row[11]),
    interruptionCount: parseInt(row[12]),
    note: row[13]
  )

proc getSession*(db: DbConn, userId: int64, sessionId: int64): Option[FocusSession] =
  let rows = db.getAllRows(
    sql("SELECT " & SessionColumns & " WHERE s.user_id = ? AND s.id = ?"),
    userId, sessionId
  )
  if rows.len == 0:
    return none(FocusSession)
  some(toFocusSession(rows[0]))

proc activeSession*(db: DbConn, userId: int64): Option[FocusSession] =
  let rows = db.getAllRows(
    sql("SELECT " & SessionColumns &
      " WHERE s.user_id = ? AND s.status IN ('running', 'paused') ORDER BY s.id DESC LIMIT 1"),
    userId
  )
  if rows.len == 0:
    return none(FocusSession)
  some(toFocusSession(rows[0]))

proc completedTodayCount*(db: DbConn, userId: int64): int =
  let today = localDateToday()
  result = int(db.scalarInt(
    sql"""SELECT COUNT(*) FROM focus_sessions
          WHERE user_id = ? AND status = 'completed'
            AND started_at >= ? AND started_at < ?""",
    userId, localDayStartIso(today), localDayStartIso(today, 1)
  ))

proc listLedger*(db: DbConn, userId: int64, filter: LedgerFilter): Ledger =
  var conditions = @["s.user_id = ?"]
  var args = @[$userId]
  if filter.projectId > 0:
    conditions.add "s.project_id = ?"
    args.add $filter.projectId
  let fromIso = if filter.fromDate.len > 0: localDayStartIso(filter.fromDate) else: ""
  let toIso = if filter.toDate.len > 0: localDayStartIso(filter.toDate, 1) else: ""
  if fromIso.len > 0:
    conditions.add "s.started_at >= ?"
    args.add fromIso
  if toIso.len > 0:
    conditions.add "s.started_at < ?"
    args.add toIso
  let limit = if filter.limit <= 0: 200 else: min(filter.limit, 500)
  let query = "SELECT " & SessionColumns & " WHERE " &
    conditions.join(" AND ") &
    " ORDER BY s.started_at DESC, s.id DESC LIMIT " & $limit
  let rows = db.getAllRows(sql(query), args)
  result = Ledger(sessions: @[], totalFocusedSeconds: 0, totalInterruptions: 0)
  for row in rows:
    let session = toFocusSession(row)
    result.sessions.add session
    if session.status == StatusCompleted:
      result.totalFocusedSeconds += session.focusedSeconds
    result.totalInterruptions += session.interruptionCount

proc weeklyStats*(db: DbConn, userId: int64, projectId = 0'i64): WeeklyStats =
  let today = localDateToday()
  result.days = @[]
  for offset in countdown(6, 0):
    let key = localDayStartIso(today, -offset)
    let dateKey = localDateKey(key)
    result.days.add DayStat(
      date: dateKey, label: formatDayLabel(dateKey), minutes: 0, sessions: 0
    )

  let windowStart = localDayStartIso(today, -6)
  var currentQuery = """SELECT s.started_at, s.focused_seconds, s.interruption_count
                        FROM focus_sessions s
                        WHERE s.user_id = ? AND s.status = 'completed'
                          AND s.started_at >= ? AND s.started_at < ?"""
  var currentArgs = @[$userId, windowStart, localDayStartIso(today, 1)]
  if projectId > 0:
    currentQuery.add " AND s.project_id = ?"
    currentArgs.add $projectId
  currentQuery.add " ORDER BY s.started_at ASC"

  for row in db.getAllRows(sql(currentQuery), currentArgs):
    let dateKey = localDateKey(row[0])
    for day in result.days.mitems:
      if day.date == dateKey:
        day.minutes += int(round(parseInt(row[1]).float / 60.0))
        day.sessions += 1
        break
    result.totalMinutes += int(round(parseInt(row[1]).float / 60.0))
    result.sessionCount += 1
    result.interruptionCount += parseInt(row[2])

  # Previous seven days, for the "% vs previous week" delta on the rail.
  var previousQuery = """SELECT COALESCE(SUM(s.focused_seconds), 0)
                         FROM focus_sessions s
                         WHERE s.user_id = ? AND s.status = 'completed'
                           AND s.started_at >= ? AND s.started_at < ?"""
  var previousArgs = @[$userId, localDayStartIso(today, -13), windowStart]
  if projectId > 0:
    previousQuery.add " AND s.project_id = ?"
    previousArgs.add $projectId
  result.previousTotalMinutes = int(round(
    parseFloat(db.getValue(sql(previousQuery), previousArgs)) / 60.0
  ))

  for day in result.days:
    result.maxMinutes = max(result.maxMinutes, day.minutes)

proc recentSessions*(db: DbConn, userId: int64, limit = 6): seq[FocusSession] =
  let rows = db.getAllRows(
    sql("SELECT " & SessionColumns &
      " WHERE s.user_id = ? ORDER BY s.started_at DESC, s.id DESC LIMIT " & $limit),
    userId
  )
  result = @[]
  for row in rows:
    result.add toFocusSession(row)

proc totalCompletedSessions*(db: DbConn, userId: int64): int =
  int(db.scalarInt(
    sql"SELECT COUNT(*) FROM focus_sessions WHERE user_id = ? AND status = 'completed'",
    userId
  ))
