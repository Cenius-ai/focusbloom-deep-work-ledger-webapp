## SQLite bootstrap: connection, PRAGMAs, schema.
##
## The database is a single file next to the project (relative path), created
## and migrated on the normal boot path so a fresh clone needs no manual step.

import std/[os, strutils]
import db_connector/db_sqlite

export db_sqlite

const SchemaStatements* = [
  """
  CREATE TABLE IF NOT EXISTS users (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    email         TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    display_name  TEXT NOT NULL,
    created_at    TEXT NOT NULL
  )
  """,
  """
  CREATE TABLE IF NOT EXISTS auth_sessions (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL UNIQUE,
    expires_at TEXT NOT NULL,
    created_at TEXT NOT NULL
  )
  """,
  """
  CREATE INDEX IF NOT EXISTS idx_auth_sessions_user ON auth_sessions(user_id)
  """,
  """
  CREATE TABLE IF NOT EXISTS projects (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name       TEXT NOT NULL,
    color      TEXT NOT NULL DEFAULT '#5B8C51',
    archived   INTEGER NOT NULL DEFAULT 0 CHECK (archived IN (0, 1)),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    UNIQUE (user_id, name)
  )
  """,
  """
  CREATE INDEX IF NOT EXISTS idx_projects_user_archived ON projects(user_id, archived)
  """,
  """
  CREATE TABLE IF NOT EXISTS focus_sessions (
    id                        INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id                   INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    project_id                INTEGER NULL REFERENCES projects(id) ON DELETE SET NULL,
    mode                      TEXT NOT NULL CHECK (mode IN ('25_5', '50_10')),
    status                    TEXT NOT NULL CHECK (status IN ('running', 'paused', 'completed', 'abandoned')),
    planned_seconds           INTEGER NOT NULL CHECK (planned_seconds > 0),
    started_at                TEXT NOT NULL,
    ended_at                  TEXT NULL,
    paused_at                 TEXT NULL,
    accumulated_paused_seconds INTEGER NOT NULL DEFAULT 0 CHECK (accumulated_paused_seconds >= 0),
    focused_seconds           INTEGER NULL CHECK (focused_seconds IS NULL OR focused_seconds >= 0),
    interruption_count        INTEGER NOT NULL DEFAULT 0 CHECK (interruption_count >= 0),
    note                      TEXT NULL,
    created_at                TEXT NOT NULL
  )
  """,
  """
  CREATE INDEX IF NOT EXISTS idx_focus_sessions_user_started
    ON focus_sessions(user_id, started_at)
  """,
  """
  CREATE INDEX IF NOT EXISTS idx_focus_sessions_user_status
    ON focus_sessions(user_id, status, started_at)
  """,
  """
  CREATE INDEX IF NOT EXISTS idx_focus_sessions_project
    ON focus_sessions(project_id)
  """,
  """
  CREATE TABLE IF NOT EXISTS timer_states (
    user_id                 INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    phase                   TEXT NOT NULL DEFAULT 'idle'
                            CHECK (phase IN ('idle', 'focus', 'short_break', 'long_break')),
    phase_started_at        TEXT NULL,
    planned_seconds         INTEGER NULL CHECK (planned_seconds IS NULL OR planned_seconds > 0),
    active_focus_session_id INTEGER NULL REFERENCES focus_sessions(id) ON DELETE SET NULL,
    updated_at              TEXT NOT NULL
  )
  """
]

proc ensureParentDirectory(path: string) =
  let directory = parentDir(path)
  if directory.len > 0 and directory != "." and not dirExists(directory):
    createDir(directory)

proc openAppDatabase*(path: string): DbConn =
  ## Opens (creating if needed) the SQLite file and applies the durability and
  ## integrity PRAGMAs before a single request is served.
  ensureParentDirectory(path)
  result = open(path, "", "", "")
  result.exec(sql"PRAGMA journal_mode = WAL")
  result.exec(sql"PRAGMA foreign_keys = ON")
  result.exec(sql"PRAGMA busy_timeout = 5000")
  result.exec(sql"PRAGMA synchronous = NORMAL")

proc migrate*(db: DbConn) =
  ## Idempotent schema creation. Safe on every boot.
  for statement in SchemaStatements:
    db.exec(sql(statement))

proc journalMode*(db: DbConn): string =
  db.getValue(sql"PRAGMA journal_mode")

proc foreignKeysEnabled*(db: DbConn): bool =
  db.getValue(sql"PRAGMA foreign_keys") == "1"

proc findRow*(db: DbConn, query: SqlQuery, args: varargs[string, `$`]): Row =
  ## Like `getRow`, but returns an empty sequence when nothing matched
  ## (db_sqlite's `getRow` hands back a row of empty strings instead).
  let rows = db.getAllRows(query, args)
  if rows.len == 0: @[] else: rows[0]

proc lastInsertId*(db: DbConn): int64 =
  result = parseBiggestInt(db.getValue(sql"SELECT last_insert_rowid()"))

proc scalarInt*(db: DbConn, query: SqlQuery, args: varargs[string, `$`]): int64 =
  let raw = db.getValue(query, args)
  if raw.len == 0: 0 else: parseBiggestInt(raw)

proc initDatabase*(path: string): DbConn =
  ## Full bootstrap used by both the server and the seed command.
  result = openAppDatabase(path)
  result.migrate()
