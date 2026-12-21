## Request plumbing shared by every route: session lookup, JSON helpers,
## same-origin checks for state-changing calls, and the security headers.

import std/[json, options, strutils, tables]
import jester
import db_connector/db_sqlite
import config, auth, models

const SecurityHeaders* = [
  ("X-Content-Type-Options", "nosniff"),
  ("X-Frame-Options", "DENY"),
  ("Referrer-Policy", "strict-origin-when-cross-origin"),
  ("Permissions-Policy", "camera=(), microphone=(), geolocation=()"),
  ("Content-Security-Policy",
   "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; " &
   "img-src 'self' data:; font-src 'self'; connect-src 'self'; " &
   "base-uri 'none'; form-action 'self'; frame-ancestors 'none'"),
  ("Cache-Control", "no-store")
]

template applySecurityHeaders*() =
  ## Used from the `before` block in the routes so every HTML/JSON response
  ## carries the same baseline headers.
  for (headerName, headerValue) in SecurityHeaders:
    responseHeaders.setHeader(headerName, headerValue)

proc sessionToken*(request: Request): string =
  request.cookies.getOrDefault(SessionCookieName, "")

proc currentUser*(db: DbConn, request: Request): Option[User] =
  auth.userForToken(db, sessionToken(request))

proc headerValue*(request: Request, name: string, fallback = ""): string =
  result = $request.headers.getOrDefault(name)
  if result.len == 0:
    result = fallback

proc isSameOriginWrite*(request: Request): bool =
  ## Defence in depth on top of the SameSite=Lax session cookie: a browser
  ## request that announces a foreign origin is rejected.
  let host = headerValue(request, "Host")
  if host.len == 0:
    return true
  var source = headerValue(request, "Origin")
  if source.len == 0:
    source = headerValue(request, "Referer")
  if source.len == 0:
    return true # non-browser client (curl, tests); the cookie keeps it safe
  for scheme in ["http://", "https://"]:
    if source.startsWith(scheme):
      source = source[scheme.len .. ^1]
      break
  let sourceHost = source.split('/')[0]
  sourceHost == host

proc parseJsonBody*(request: Request): JsonNode =
  ## Returns a JObject or nil when the body is missing/invalid.
  let raw = request.body
  if raw.len == 0:
    return nil
  try:
    result = parseJson(raw)
  except JsonParsingError, ValueError:
    result = nil

proc strField*(body: JsonNode, key: string, fallback = ""): string =
  if body.isNil or body.kind != JObject or not body.hasKey(key):
    return fallback
  let node = body[key]
  case node.kind
  of JString: node.getStr
  of JInt: $node.getInt
  of JBool: (if node.getBool: "true" else: "false")
  of JFloat: $node.getFloat
  else: fallback

proc intField*(body: JsonNode, key: string, fallback = 0'i64): int64 =
  if body.isNil or body.kind != JObject or not body.hasKey(key):
    return fallback
  let node = body[key]
  case node.kind
  of JInt: node.getInt
  of JString:
    try:
      parseBiggestInt(node.getStr.strip())
    except ValueError:
      fallback
  else: fallback

proc boolField*(body: JsonNode, key: string, fallback = false): bool =
  if body.isNil or body.kind != JObject or not body.hasKey(key):
    return fallback
  let node = body[key]
  case node.kind
  of JBool: node.getBool
  of JInt: node.getInt != 0
  of JString: node.getStr.strip().toLowerAscii in ["true", "1", "on", "yes"]
  else: fallback

proc queryInt*(request: Request, key: string, fallback = 0'i64): int64 =
  let raw = request.params.getOrDefault(key, "").strip()
  if raw.len == 0:
    return fallback
  try:
    parseBiggestInt(raw)
  except ValueError:
    fallback

proc queryStr*(request: Request, key: string, fallback = ""): string =
  request.params.getOrDefault(key, fallback).strip()

proc errorJson*(message: string, field = ""): JsonNode =
  result = %*{"error": message}
  if field.len > 0:
    result["field"] = %field

template sendJson*(code: HttpCode, node: JsonNode) =
  resp(code, $node, "application/json")

template sendError*(code: HttpCode, message: string, field = "") =
  resp(code, $errorJson(message, field), "application/json")
