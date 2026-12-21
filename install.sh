#!/bin/sh
# Install Focusbloom: fetch Nim dependencies, build the binary, create the
# schema and seed the demo ledger. Exits without starting the server.
set -eu
cd "$(dirname "$0")"

command -v nim >/dev/null 2>&1 || { echo "MISSING TOOLCHAIN: nim (Nim 2.0+ required)"; exit 1; }
command -v nimble >/dev/null 2>&1 || { echo "MISSING TOOLCHAIN: nimble"; exit 1; }
command -v gcc >/dev/null 2>&1 || { echo "MISSING TOOLCHAIN: a C compiler (gcc)"; exit 1; }
command -v cc >/dev/null 2>&1 || true

if [ ! -f .env ]; then
  cp .env.example .env
  echo "[install] wrote .env from .env.example (all values are optional)"
fi

echo "[install] resolving Nim dependencies (jester, db_connector, nimcrypto)"
nimble build -y --silent

echo "[install] creating the schema and seeding the demo ledger"
bash seed.sh

echo "[install] complete. Start the app with: ./start.sh"
