## Timestamp helpers.
##
## Every instant is stored as UTC ISO-8601 text (`2024-05-17T21:04:00Z`) so
## string comparison in SQL orders correctly. Day-level grouping (the weekly
## chart, the "completed today" counter) happens in the server's local zone,
## which is what a person means by "today".

import std/[times, strutils, math]

const IsoFormat* = "yyyy-MM-dd'T'HH:mm:ss'Z'"
const DateFormat* = "yyyy-MM-dd"

proc toIso*(moment: DateTime): string =
  moment.utc.format(IsoFormat)

proc nowIso*(): string =
  toIso(getTime().utc)

proc parseIso*(value: string): DateTime =
  parse(value, IsoFormat, utc())

proc unixSeconds*(value: string): int64 =
  ## Epoch seconds for a stored timestamp; 0 when the column is empty/unparsable.
  if value.len == 0:
    return 0
  try:
    result = parseIso(value).toTime.toUnix
  except ValueError, TimeParseError:
    result = 0

proc isoAtLocal*(dayOffset, hour, minute: int): string =
  ## Timestamp for a local wall-clock moment `dayOffset` days from today.
  let today = now().local + initTimeInterval(days = dayOffset)
  let moment = dateTime(
    year = today.year,
    month = today.month,
    monthday = today.monthday,
    hour = hour,
    minute = minute,
    second = 0,
    zone = local()
  )
  toIso(moment)

proc localDateKey*(value: string): string =
  ## `YYYY-MM-DD` in the server's local zone for a stored UTC timestamp.
  if value.len == 0:
    return ""
  try:
    result = parseIso(value).local.format(DateFormat)
  except ValueError, TimeParseError:
    result = ""

proc localDateToday*(): string =
  now().local.format(DateFormat)

proc localMidnightIso*(dayOffset = 0): string =
  ## UTC timestamp of local midnight, `dayOffset` days from today.
  isoAtLocal(dayOffset, 0, 0)

proc localDayStartIso*(dateKey: string, dayOffset = 0): string =
  ## UTC timestamp of local midnight for `YYYY-MM-DD` (+ optional day offset).
  ## Used to turn a day-level filter into an exact timestamp range.
  if dateKey.len == 0:
    return ""
  try:
    let parsed = parse(dateKey, DateFormat, utc())
    let moment = dateTime(
      year = parsed.year, month = parsed.month, monthday = parsed.monthday,
      hour = 0, minute = 0, second = 0, zone = local()
    ) + initTimeInterval(days = dayOffset)
    result = toIso(moment)
  except ValueError, TimeParseError:
    result = ""

proc parseDateKey*(value: string): bool =
  ## True when `value` is an empty string or a real `YYYY-MM-DD` date.
  if value.len == 0:
    return true
  if value.len != 10:
    return false
  try:
    discard parse(value, DateFormat, utc())
    true
  except ValueError, TimeParseError:
    false

proc formatClock*(totalSeconds: int): string =
  ## 1500 -> "25:00"
  let safe = max(0, totalSeconds)
  let minutes = safe div 60
  let seconds = safe mod 60
  result = $minutes & ":" & (if seconds < 10: "0" & $seconds else: $seconds)

proc formatMinutes*(minutes: int): string =
  ## Human duration from whole minutes: 135 -> "2h 15m", 45 -> "45m".
  if minutes <= 0:
    return "0m"
  let hours = minutes div 60
  let rest = minutes mod 60
  if hours == 0:
    return $rest & "m"
  if rest == 0:
    return $hours & "h"
  result = $hours & "h " & $rest & "m"

proc formatSecondsAsMinutes*(seconds: int): string =
  formatMinutes(int(round(seconds.float / 60.0)))

proc formatHours*(minutes: int): string =
  ## One decimal hour label with a real zero: 390 -> "6.5".
  result = formatFloat(minutes.float / 60.0, ffDecimal, 1)

proc formatDayLabel*(dateKey: string): string =
  ## `2024-05-13` -> `Mon 13`
  try:
    let parsed = parse(dateKey, DateFormat, utc())
    result = parsed.format("ddd d")
  except ValueError, TimeParseError:
    result = dateKey

proc formatDayLong*(dateKey: string): string =
  ## `2024-05-13` -> `Mon 13 May 2024`
  try:
    let parsed = parse(dateKey, DateFormat, utc())
    result = parsed.format("ddd d MMM yyyy")
  except ValueError, TimeParseError:
    result = dateKey

proc formatDateTime*(isoValue: string): string =
  ## `2024-05-13T09:15:00Z` -> `Mon 13 May, 09:15` in local time.
  if isoValue.len == 0:
    return "—"
  try:
    result = parseIso(isoValue).local.format("ddd d MMM, HH:mm")
  except ValueError, TimeParseError:
    result = "—"

proc formatTime*(isoValue: string): string =
  if isoValue.len == 0:
    return "—"
  try:
    result = parseIso(isoValue).local.format("HH:mm")
  except ValueError, TimeParseError:
    result = "—"

proc formatWeekday*(isoValue: string): string =
  if isoValue.len == 0:
    return "—"
  try:
    result = parseIso(isoValue).local.format("ddd")
  except ValueError, TimeParseError:
    result = "—"

proc lastNDays*(count: int): seq[string] =
  ## Local date keys for the last `count` days, oldest first.
  result = @[]
  for offset in countdown(0, count - 1):
    let day = now().local + initTimeInterval(days = -offset)
    result.add day.format(DateFormat)
