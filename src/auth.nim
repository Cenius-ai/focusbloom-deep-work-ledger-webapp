## Accounts, password hashing and server-side sessions.
##
## Passwords are stored as salted PBKDF2-HMAC-SHA256 digests; session tokens are
## random 256-bit values delivered in an HttpOnly cookie and stored only as
## their SHA-256 digest, so a database read never yields a usable credential.

import std/[strutils, options, tables, times]
import nimcrypto, nimcrypto/pbkdf2, nimcrypto/sysrand
import db_connector/db_sqlite
import config, timeutil, models, db

const
  PasswordScheme* = "pbkdf2_sha256"
  Pbkdf2Iterations* = 120_000
  SaltBytes = 16
  KeyBytes = 32
  TokenBytes = 32
  LoginWindowSeconds = 300'i64
  LoginMaxAttempts = 30

type
  AuthOutcome* = enum
    authOk, authBadCredentials

  SessionTicket* = object
    token*: string
    expiresAt*: string

var loginAttempts {.threadvar.}: Table[string, tuple[count: int, windowStart: int64]]

proc toHexString(bytes: openArray[byte]): string =
  const digits = "0123456789abcdef"
  result = newStringOfCap(bytes.len * 2)
  for value in bytes:
    result.add digits[int(value shr 4)]
    result.add digits[int(value and 0x0F)]

proc fromHexString(value: string): seq[byte] =
  if value.len mod 2 != 0:
    return @[]
  result = newSeq[byte](value.len div 2)
  for index in 0 ..< result.len:
    let pair = value[index * 2 .. index * 2 + 1]
    try:
      result[index] = byte(parseHexInt(pair))
    except ValueError:
      return @[]

proc constantTimeEquals(first, second: string): bool =
  ## Length-independent comparison so a wrong password cannot be recovered by
  ## timing the comparison.
  var difference = first.len xor second.len
  let length = max(first.len, second.len)
  for index in 0 ..< length:
    let a = if index < first.len: ord(first[index]) else: 0
    let b = if index < second.len: ord(second[index]) else: 0
    difference = difference or (a xor b)
  difference == 0

proc randomHex(bytes: int): string =
  var buffer = newSeq[byte](bytes)
  if randomBytes(buffer) != bytes:
    raise newException(IOError, "secure random source unavailable")
  toHexString(buffer)

proc hashPassword*(password: string): string =
  ## `pbkdf2_sha256$<iterations>$<salt hex>$<digest hex>`
  var salt = newSeq[byte](SaltBytes)
  if randomBytes(salt) != SaltBytes:
    raise newException(IOError, "secure random source unavailable")
  let digest = pbkdf2(sha256, password, salt, Pbkdf2Iterations, KeyBytes)
  PasswordScheme & "$" & $Pbkdf2Iterations & "$" & toHexString(salt) & "$" &
    toHexString(digest)

proc verifyPassword*(password, stored: string): bool =
  let parts = stored.split('$')
  if parts.len != 4 or parts[0] != PasswordScheme:
    return false
  var iterations = Pbkdf2Iterations
  try:
    iterations = parseInt(parts[1])
  except ValueError:
    return false
  if iterations < 1000:
    return false
  let salt = fromHexString(parts[2])
  if salt.len == 0:
    return false
  let digest = pbkdf2(sha256, password, salt, iterations, KeyBytes)
  constantTimeEquals(toHexString(digest), parts[3].toLowerAscii)

proc newSessionToken*(): string =
  randomHex(TokenBytes)

proc hashToken*(token: string): string =
  toHexString(sha256.digest(token).data)

proc normalizeEmail*(email: string): string =
  email.strip().toLowerAscii

proc validEmail*(email: string): bool =
  ## Deliberately narrow: one `@`, a dot in the domain, no spaces, bounded.
  let value = normalizeEmail(email)
  if value.len < 5 or value.len > 254:
    return false
  if value.count('@') != 1:
    return false
  let at = value.find('@')
  let local = value[0 ..< at]
  let domain = value[at + 1 .. ^1]
  if local.len == 0 or domain.len < 3:
    return false
  if domain.find('.') < 1 or domain[^1] == '.':
    return false
  for character in value:
    if character in {' ', '\t', '\n', '\r', '<', '>', '"', '\'', '\\'}:
      return false
  true

proc passwordProblem*(password: string): string =
  ## Empty string means "acceptable".
  if password.len < 8:
    return "Use at least 8 characters."
  if password.len > 200:
    return "Use 200 characters or fewer."
  if password.count({'0'..'9'}) == 0 or password.count({'A'..'Z'} + {'a'..'z'}) == 0:
    return "Mix letters and at least one number."
  ""

proc displayNameProblem*(name: string): string =
  let value = name.strip()
  if value.len < 2:
    return "Use at least 2 characters."
  if value.len > 60:
    return "Use 60 characters or fewer."
  ""

proc findUserByEmail*(db: DbConn, email: string): Option[User] =
  let row = db.findRow(
    sql"SELECT id, email, display_name, created_at FROM users WHERE email = ?",
    normalizeEmail(email)
  )
  if row.len == 0:
    return none(User)
  some(User(
    id: parseBiggestInt(row[0]),
    email: row[1],
    displayName: row[2],
    createdAt: row[3]
  ))

proc findUserById*(db: DbConn, id: int64): Option[User] =
  let row = db.findRow(
    sql"SELECT id, email, display_name, created_at FROM users WHERE id = ?", id
  )
  if row.len == 0:
    return none(User)
  some(User(
    id: parseBiggestInt(row[0]),
    email: row[1],
    displayName: row[2],
    createdAt: row[3]
  ))

proc createUser*(db: DbConn, email, displayName: string, passwordHash: string): int64 =
  db.exec(
    sql"INSERT INTO users (email, password_hash, display_name, created_at) VALUES (?, ?, ?, ?)",
    normalizeEmail(email), passwordHash, displayName.strip(), nowIso()
  )
  result = db.lastInsertId()

proc emailTaken*(db: DbConn, email: string): bool =
  db.scalarInt(sql"SELECT COUNT(*) FROM users WHERE email = ?", normalizeEmail(email)) > 0

proc authenticate*(db: DbConn, email, password: string): AuthOutcome =
  let user = findUserByEmail(db, email)
  if user.isNone:
    # Hash anyway so a missing account and a wrong password cost the same.
    discard verifyPassword(password, PasswordScheme & "$" & $Pbkdf2Iterations & "$00$00")
    return authBadCredentials
  let stored = db.getValue(sql"SELECT password_hash FROM users WHERE id = ?", user.get.id)
  if verifyPassword(password, stored): authOk else: authBadCredentials

proc openSession*(db: DbConn, userId: int64): SessionTicket =
  let token = newSessionToken()
  let expiresAt = toIso((getTime() + initTimeInterval(days = SessionLifetimeDays)).utc)
  db.exec(
    sql"INSERT INTO auth_sessions (user_id, token_hash, expires_at, created_at) VALUES (?, ?, ?, ?)",
    userId, hashToken(token), expiresAt, nowIso()
  )
  SessionTicket(token: token, expiresAt: expiresAt)

proc userForToken*(db: DbConn, token: string): Option[User] =
  if token.len == 0:
    return none(User)
  let row = db.findRow(
    sql"""SELECT u.id, u.email, u.display_name, u.created_at
          FROM auth_sessions s
          JOIN users u ON u.id = s.user_id
          WHERE s.token_hash = ? AND s.expires_at > ?""",
    hashToken(token), nowIso()
  )
  if row.len == 0:
    return none(User)
  some(User(
    id: parseBiggestInt(row[0]),
    email: row[1],
    displayName: row[2],
    createdAt: row[3]
  ))

proc closeSession*(db: DbConn, token: string) =
  if token.len == 0:
    return
  db.exec(sql"DELETE FROM auth_sessions WHERE token_hash = ?", hashToken(token))

proc pruneExpiredSessions*(db: DbConn) =
  db.exec(sql"DELETE FROM auth_sessions WHERE expires_at <= ?", nowIso())

proc loginAllowed*(key: string): bool =
  ## Small in-process sliding window; this app serves one process, one thread.
  let now = getTime().toUnix
  if loginAttempts.len > 2048:
    loginAttempts.clear()
  var entry = loginAttempts.getOrDefault(key, (count: 0, windowStart: now))
  if now - entry.windowStart >= LoginWindowSeconds:
    entry = (count: 0, windowStart: now)
  entry.count = entry.count + 1
  loginAttempts[key] = entry
  result = entry.count <= LoginMaxAttempts
