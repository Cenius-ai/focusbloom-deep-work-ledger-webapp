## Projects: the tags that focus sessions are filed under.

import std/[strutils, options]
import db_connector/db_sqlite
import models, timeutil, db

proc projectNameProblem*(name: string): string =
  let value = name.strip()
  if value.len == 0:
    return "Give the project a name."
  if value.len > 60:
    return "Use 60 characters or fewer."
  for character in value:
    if ord(character) < 32:
      return "Use printable characters only."
  ""

proc projectFromRow(row: Row): Project =
  Project(
    id: parseBiggestInt(row[0]),
    name: row[1],
    color: row[2],
    archived: row[3] == "1",
    sessionCount: parseInt(row[4]),
    focusedSeconds: parseBiggestInt(row[5])
  )

proc listProjects*(db: DbConn, userId: int64): seq[Project] =
  let rows = db.getAllRows(sql"""
    SELECT p.id, p.name, p.color, p.archived,
           (SELECT COUNT(*) FROM focus_sessions s
             WHERE s.project_id = p.id AND s.user_id = p.user_id),
           (SELECT COALESCE(SUM(s.focused_seconds), 0) FROM focus_sessions s
             WHERE s.project_id = p.id AND s.user_id = p.user_id
               AND s.status = 'completed')
    FROM projects p
    WHERE p.user_id = ?
    ORDER BY p.archived ASC, p.name COLLATE NOCASE ASC
  """, userId)
  result = @[]
  for row in rows:
    result.add projectFromRow(row)

proc activeProjects*(db: DbConn, userId: int64): seq[Project] =
  for project in listProjects(db, userId):
    if not project.archived:
      result.add project

proc getProject*(db: DbConn, userId, projectId: int64): Option[Project] =
  let rows = db.getAllRows(sql"""
    SELECT p.id, p.name, p.color, p.archived,
           (SELECT COUNT(*) FROM focus_sessions s
             WHERE s.project_id = p.id AND s.user_id = p.user_id),
           (SELECT COALESCE(SUM(s.focused_seconds), 0) FROM focus_sessions s
             WHERE s.project_id = p.id AND s.user_id = p.user_id
               AND s.status = 'completed')
    FROM projects p
    WHERE p.user_id = ? AND p.id = ?
  """, userId, projectId)
  if rows.len == 0:
    return none(Project)
  some(projectFromRow(rows[0]))

proc projectNameTaken*(db: DbConn, userId: int64, name: string, exceptId = 0'i64): bool =
  db.scalarInt(
    sql"SELECT COUNT(*) FROM projects WHERE user_id = ? AND name = ? COLLATE NOCASE AND id != ?",
    userId, name.strip(), exceptId
  ) > 0

proc createProject*(db: DbConn, userId: int64, name, color: string): int64 =
  let stamp = nowIso()
  db.exec(
    sql"INSERT INTO projects (user_id, name, color, archived, created_at, updated_at) VALUES (?, ?, ?, 0, ?, ?)",
    userId, name.strip(), normalizedColor(color), stamp, stamp
  )
  result = db.lastInsertId()

proc saveProject*(db: DbConn, userId: int64, projectId: int64, name, color: string,
                  archived: bool): bool =
  let project = getProject(db, userId, projectId)
  if project.isNone:
    return false
  db.exec(
    sql"UPDATE projects SET name = ?, color = ?, archived = ?, updated_at = ? WHERE id = ? AND user_id = ?",
    name.strip(), normalizedColor(color), (if archived: 1 else: 0), nowIso(), projectId, userId
  )
  true

proc setArchived*(db: DbConn, userId, projectId: int64, archived: bool): bool =
  let project = getProject(db, userId, projectId)
  if project.isNone:
    return false
  db.exec(
    sql"UPDATE projects SET archived = ?, updated_at = ? WHERE id = ? AND user_id = ?",
    (if archived: 1 else: 0), nowIso(), projectId, userId
  )
  true

proc deleteProject*(db: DbConn, userId, projectId: int64): bool =
  ## Sessions keep their focused minutes; the FK sets project_id to NULL so the
  ## ledger shows them as Unassigned.
  if getProject(db, userId, projectId).isNone:
    return false
  db.exec(sql"DELETE FROM projects WHERE id = ? AND user_id = ?", projectId, userId)
  true
