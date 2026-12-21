## Runtime configuration for Focusbloom.
##
## Everything here is optional: the app boots on a fresh checkout with no
## environment file at all. Values are read with development defaults so a
## clone never dies on a missing variable.

import std/[os, strutils]

const
  AppName* = "Focusbloom Deep Work Ledger"
  AppShortName* = "Focusbloom"
  DefaultPort* = 5000
  DefaultDatabasePath* = "./focusbloom.db"
  SessionCookieName* = "fb_session"
  SessionLifetimeDays* = 14
  ## The standard demo identity. Seeded idempotently at boot through the same
  ## password-hashing path every other account uses.
  DemoEmail* = "cenius@cenius.ai"
  DemoDisplayName* = "Cenius"
  DemoPassword* = "cenius"

proc loadDotEnv*(path = ".env") =
  ## Minimal `.env` loader: KEY=VALUE lines, `#` comments, optional quotes.
  ## Values already present in the process environment always win, so the file
  ## is a convenience and never a requirement.
  if not fileExists(path):
    return
  for rawLine in lines(path):
    let line = rawLine.strip()
    if line.len == 0 or line[0] == '#':
      continue
    let equals = line.find('=')
    if equals <= 0:
      continue
    let key = line[0 ..< equals].strip()
    var value = line[equals + 1 .. ^1].strip()
    if value.len >= 2 and (value[0] == '"' or value[0] == '\'') and value[^1] == value[0]:
      value = value[1 .. ^2]
    if key.len == 0 or getEnv(key).len > 0:
      continue
    var validKey = true
    for character in key:
      if character notin {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
        validKey = false
    if not validKey:
      continue
    try:
      putEnv(key, value)
    except OSError:
      discard

proc portFromEnv*(): int =
  ## Reads PORT, falling back to the stack default of 5000.
  let raw = getEnv("PORT", "").strip()
  if raw.len == 0:
    return DefaultPort
  try:
    result = parseInt(raw)
  except ValueError:
    return DefaultPort
  if result <= 0 or result > 65535:
    result = DefaultPort

proc staticDir*(): string =
  ## The `public/` directory, resolved from the working directory first and
  ## from the executable's directory second, so the binary serves its assets
  ## no matter where it is launched from.
  let fromCwd = getCurrentDir() / "public"
  if dirExists(fromCwd):
    return fromCwd
  let fromExe = getAppDir() / "public"
  if dirExists(fromExe):
    return fromExe
  fromCwd

proc databasePath*(): string =
  ## Reads FOCUSBLOOM_DB, falling back to a file next to the binary.
  let raw = getEnv("FOCUSBLOOM_DB", "").strip()
  if raw.len == 0: DefaultDatabasePath else: raw
