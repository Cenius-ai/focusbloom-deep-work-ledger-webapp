## JSON projections of the stored rows. Kept in one place so the browser and
## the tests see exactly the same field names.

import std/json
import models

proc toJson*(user: User): JsonNode =
  %*{
    "id": user.id,
    "email": user.email,
    "display_name": user.displayName,
    "created_at": user.createdAt
  }

proc toJson*(project: Project): JsonNode =
  %*{
    "id": project.id,
    "name": project.name,
    "color": project.color,
    "archived": project.archived,
    "session_count": project.sessionCount,
    "focused_seconds": project.focusedSeconds
  }

proc toJsonList*(projects: seq[Project]): JsonNode =
  result = newJArray()
  for project in projects:
    result.add toJson(project)

proc toJson*(session: FocusSession): JsonNode =
  result = %*{
    "id": session.id,
    "project": newJNull(),
    "mode": session.mode,
    "mode_label": modeLabel(session.mode),
    "status": session.status,
    "status_label": statusLabel(session.status),
    "planned_seconds": session.plannedSeconds,
    "started_at": session.startedAt,
    "ended_at": session.endedAt,
    "paused_at": session.pausedAt,
    "accumulated_paused_seconds": session.accumulatedPausedSeconds,
    "focused_seconds": session.focusedSeconds,
    "interruption_count": session.interruptionCount,
    "note": session.note
  }
  if session.hasProject:
    result["project"] = %*{
      "id": session.projectId,
      "name": session.projectName,
      "color": session.projectColor
    }

proc toJson*(snapshot: TimerSnapshot): JsonNode =
  result = %*{
    "phase": snapshot.phase,
    "phase_label": phaseLabel(snapshot.phase),
    "remaining_seconds": snapshot.remainingSeconds,
    "planned_seconds": snapshot.plannedSeconds,
    "completed_today": snapshot.completedToday,
    "blocks_until_long_break": snapshot.blocksUntilLongBreak,
    "has_session": snapshot.hasSession,
    "session": newJNull()
  }
  if snapshot.hasSession:
    result["session"] = toJson(snapshot.session)

proc toJson*(stats: WeeklyStats): JsonNode =
  var days = newJArray()
  for day in stats.days:
    days.add %*{
      "date": day.date,
      "label": day.label,
      "minutes": day.minutes,
      "sessions": day.sessions
    }
  %*{
    "days": days,
    "total_minutes": stats.totalMinutes,
    "previous_total_minutes": stats.previousTotalMinutes,
    "session_count": stats.sessionCount,
    "interruption_count": stats.interruptionCount,
    "max_minutes": stats.maxMinutes
  }

proc toJson*(ledger: Ledger): JsonNode =
  var rows = newJArray()
  for session in ledger.sessions:
    rows.add toJson(session)
  %*{
    "sessions": rows,
    "count": ledger.sessions.len,
    "total_focused_seconds": ledger.totalFocusedSeconds,
    "total_interruptions": ledger.totalInterruptions
  }
