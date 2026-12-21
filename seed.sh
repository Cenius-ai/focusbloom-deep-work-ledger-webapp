#!/bin/sh
# Seed Focusbloom's demo ledger. Compiles the standalone seed command, runs it,
# and exits — the HTTP server is a separate command (./start.sh).
set -eu
cd "$(dirname "$0")"

command -v nim >/dev/null 2>&1 || { echo "MISSING TOOLCHAIN: nim (Nim 2.0+ required)"; exit 1; }

echo "[seed] compiling the seed command"
nim c --hints:off --path:src -o:scripts/.seed_bin scripts/seed.nim

echo "[seed] seeding the demo ledger"
./scripts/.seed_bin
