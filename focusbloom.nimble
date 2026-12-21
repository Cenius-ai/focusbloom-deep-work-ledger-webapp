# Package

version       = "0.1.0"
author        = "Focusbloom contributors"
description   = "Focusbloom Deep Work Ledger - a Pomodoro-style deep-work ledger built with Nim and Jester"
license       = "MIT"
srcDir        = "src"
bin           = @["focusbloom"]

# Dependencies

requires "nim >= 2.0.0"
requires "jester >= 0.6.0"
requires "db_connector >= 0.1.0"
requires "nimcrypto >= 0.5.4"

# Tasks

task test, "Run the Focusbloom test suite":
  exec "nimble build -y --silent"
  exec "nim c -r --path:src --hints:off --out:tests/all_bin tests/all.nim"
