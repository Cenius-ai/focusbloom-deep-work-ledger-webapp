#!/bin/sh
# Start Focusbloom on 0.0.0.0:$PORT (default 5000). Builds the binary if it is
# missing, then keeps the server in the foreground.
set -eu
cd "$(dirname "$0")"

if [ ! -x ./focusbloom ]; then
  echo "[start] focusbloom binary missing — building it"
  nimble build -y --silent
fi

PORT="${PORT:-5000}"
export PORT
echo "[start] Focusbloom on http://0.0.0.0:${PORT} (demo: cenius@cenius.ai / cenius)"
exec ./focusbloom
