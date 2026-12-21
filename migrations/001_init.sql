-- Focusbloom Deep Work Ledger — initial schema.
--
-- Applied automatically at boot by src/db.nim (which carries the same
-- statements so a fresh clone needs no separate migrate step). Kept here as the
-- reference migration for the open-source repository.

PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS users (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  email         TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  display_name  TEXT NOT NULL,
  created_at    TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS auth_sessions (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash TEXT NOT NULL UNIQUE,
  expires_at TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_auth_sessions_user ON auth_sessions(user_id);

CREATE TABLE IF NOT EXISTS projects (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name       TEXT NOT NULL,
  color      TEXT NOT NULL DEFAULT '#5B8C51',
  archived   INTEGER NOT NULL DEFAULT 0 CHECK (archived IN (0, 1)),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (user_id, name)
);

CREATE INDEX IF NOT EXISTS idx_projects_user_archived ON projects(user_id, archived);

CREATE TABLE IF NOT EXISTS focus_sessions (
  id                         INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id                    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  project_id                 INTEGER NULL REFERENCES projects(id) ON DELETE SET NULL,
  mode                       TEXT NOT NULL CHECK (mode IN ('25_5', '50_10')),
  status                     TEXT NOT NULL CHECK (status IN ('running', 'paused', 'completed', 'abandoned')),
  planned_seconds            INTEGER NOT NULL CHECK (planned_seconds > 0),
  started_at                 TEXT NOT NULL,
  ended_at                   TEXT NULL,
  paused_at                  TEXT NULL,
  accumulated_paused_seconds INTEGER NOT NULL DEFAULT 0 CHECK (accumulated_paused_seconds >= 0),
  focused_seconds            INTEGER NULL CHECK (focused_seconds IS NULL OR focused_seconds >= 0),
  interruption_count         INTEGER NOT NULL DEFAULT 0 CHECK (interruption_count >= 0),
  note                       TEXT NULL,
  created_at                 TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_focus_sessions_user_started ON focus_sessions(user_id, started_at);
CREATE INDEX IF NOT EXISTS idx_focus_sessions_user_status ON focus_sessions(user_id, status, started_at);
CREATE INDEX IF NOT EXISTS idx_focus_sessions_project ON focus_sessions(project_id);

CREATE TABLE IF NOT EXISTS timer_states (
  user_id                 INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  phase                   TEXT NOT NULL DEFAULT 'idle'
                          CHECK (phase IN ('idle', 'focus', 'short_break', 'long_break')),
  phase_started_at        TEXT NULL,
  planned_seconds         INTEGER NULL CHECK (planned_seconds IS NULL OR planned_seconds > 0),
  active_focus_session_id INTEGER NULL REFERENCES focus_sessions(id) ON DELETE SET NULL,
  updated_at              TEXT NOT NULL
);
