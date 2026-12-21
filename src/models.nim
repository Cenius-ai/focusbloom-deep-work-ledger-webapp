## Value types shared by the services, the JSON API and the HTML views.

import std/[strutils, math]
import timeutil

const
  Mode25* = "25_5"
  Mode50* = "50_10"
  Modes* = [Mode25, Mode50]
  LongBreakSeconds* = 20 * 60
  BlocksPerLongBreak* = 4

  StatusRunning* = "running"
  StatusPaused* = "paused"
  StatusCompleted* = "completed"
  StatusAbandoned* = "abandoned"

  PhaseIdle* = "idle"
  PhaseFocus* = "focus"
  PhaseShortBreak* = "short_break"
  PhaseLongBreak* = "long_break"

  ProjectPalette* = [
    "#bd9121", "#0072B2", "#D55E00", "#009E73", "#CC79A7", "#132030"
  ]

type
  User* = object
    id*: int64
    email*: string
    displayName*: string
    createdAt*: string

  Project* = object
    id*: int64
    name*: string
    color*: string
    archived*: bool
    sessionCount*: int
    focusedSeconds*: int64

  FocusSession* = object
    id*: int64
    projectId*: int64 ## 0 when the session is Unassigned
    projectName*: string
    projectColor*: string
    mode*: string
    status*: string
    plannedSeconds*: int
    startedAt*: string
    endedAt*: string
    pausedAt*: string
    accumulatedPausedSeconds*: int
    focusedSeconds*: int
    interruptionCount*: int
    note*: string

  TimerState* = object
    phase*: string
    phaseStartedAt*: string
    plannedSeconds*: int
    activeFocusSessionId*: int64

  TimerSnapshot* = object
    phase*: string
    remainingSeconds*: int
    plannedSeconds*: int
    session*: FocusSession
    hasSession*: bool
    completedToday*: int
    blocksUntilLongBreak*: int

  DayStat* = object
    date*: string
    label*: string
    minutes*: int
    sessions*: int

  WeeklyStats* = object
    days*: seq[DayStat]
    totalMinutes*: int
    previousTotalMinutes*: int
    sessionCount*: int
    interruptionCount*: int
    maxMinutes*: int

  LedgerFilter* = object
    projectId*: int64 ## 0 = every project
    fromDate*: string ## `YYYY-MM-DD`, empty = no lower bound
    toDate*: string   ## `YYYY-MM-DD`, empty = no upper bound
    limit*: int

  Ledger* = object
    sessions*: seq[FocusSession]
    totalFocusedSeconds*: int64
    totalInterruptions*: int

proc modeFocusSeconds*(mode: string): int =
  if mode == Mode50: 50 * 60 else: 25 * 60

proc modeShortBreakSeconds*(mode: string): int =
  if mode == Mode50: 10 * 60 else: 5 * 60

proc modeLabel*(mode: string): string =
  if mode == Mode50: "50 / 10" else: "25 / 5"

proc modeShortLabel*(mode: string): string =
  if mode == Mode50: "50/10" else: "25/5"

proc isValidMode*(mode: string): bool =
  mode == Mode25 or mode == Mode50

proc statusLabel*(status: string): string =
  case status
  of StatusRunning: "Running"
  of StatusPaused: "Paused"
  of StatusCompleted: "Completed"
  of StatusAbandoned: "Abandoned"
  else: "Unknown"

proc phaseLabel*(phase: string): string =
  case phase
  of PhaseFocus: "Focus"
  of PhaseShortBreak: "Short break"
  of PhaseLongBreak: "Long break"
  else: "Idle"

proc isBreak*(phase: string): bool =
  phase == PhaseShortBreak or phase == PhaseLongBreak

proc hasProject*(session: FocusSession): bool =
  session.projectId > 0

proc projectLabel*(session: FocusSession): string =
  if session.hasProject: session.projectName else: "Unassigned"

proc projectColorOr*(session: FocusSession, fallback = "#5a6471"): string =
  if session.hasProject and session.projectColor.len > 0: session.projectColor
  else: fallback

proc isValidColor*(value: string): bool =
  ## Only 6-digit hex colours are accepted; they are also the only form chart
  ## and SVG rendering can rely on.
  if value.len != 7 or value[0] != '#':
    return false
  for index in 1 .. 6:
    if value[index] notin {'0'..'9', 'a'..'f', 'A'..'F'}:
      return false
  true

proc normalizedColor*(value: string): string =
  if isValidColor(value): value.toLowerAscii else: "#5B8C51"

proc focusedMinutes*(session: FocusSession): int =
  int(round(session.focusedSeconds.float / 60.0))

proc durationLabel*(session: FocusSession): string =
  formatSecondsAsMinutes(session.focusedSeconds)
