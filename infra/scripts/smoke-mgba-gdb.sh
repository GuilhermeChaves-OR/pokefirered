#!/usr/bin/env bash
set -Eeuo pipefail

if (($# < 1 || $# > 2)); then
    echo "Usage: $0 ROM_PATH [GDB_PORT]" >&2
    exit 2
fi

ROM_PATH="$(realpath -- "$1")"
GDB_PORT="${2:-${MGBA_GDB_PORT:-2345}}"
MGBA_BIN="${MGBA_BIN:-/usr/games/mgba}"
GDB_BIN="${GDB_BIN:-gdb-multiarch}"
STARTUP_TIMEOUT="${MGBA_STARTUP_TIMEOUT:-20}"

if [[ ! -f "$ROM_PATH" ]]; then
    echo "ERROR: ROM not found: $ROM_PATH" >&2
    exit 1
fi
if [[ ! -x "$MGBA_BIN" ]]; then
    echo "ERROR: mGBA executable not found or not executable: $MGBA_BIN" >&2
    exit 1
fi
if ! command -v "$GDB_BIN" >/dev/null 2>&1; then
    echo "ERROR: GDB client not found: $GDB_BIN" >&2
    exit 1
fi
if ! [[ "$GDB_PORT" =~ ^[0-9]+$ ]] || ((GDB_PORT < 1 || GDB_PORT > 65535)); then
    echo "ERROR: invalid TCP port: $GDB_PORT" >&2
    exit 2
fi

TMP_DIR="$(mktemp -d)"
MGBA_LOG="$TMP_DIR/mgba.log"
GDB_LOG="$TMP_DIR/gdb.log"
MGBA_PID=""

cleanup() {
    if [[ -n "$MGBA_PID" ]] && kill -0 "$MGBA_PID" 2>/dev/null; then
        kill "$MGBA_PID" 2>/dev/null || true
        wait "$MGBA_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT INT TERM

export SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-dummy}"
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"

echo "Starting mGBA SDL frontend with GDB remote on port $GDB_PORT..."
"$MGBA_BIN" -g -C "debugger.gdb.port=$GDB_PORT" "$ROM_PATH" >"$MGBA_LOG" 2>&1 &
MGBA_PID=$!

deadline=$((SECONDS + STARTUP_TIMEOUT))
connected=0

while ((SECONDS < deadline)); do
    if ! kill -0 "$MGBA_PID" 2>/dev/null; then
        echo "ERROR: mGBA exited before accepting a debugger connection." >&2
        cat "$MGBA_LOG" >&2
        exit 1
    fi

    if timeout 8 "$GDB_BIN" -q -nx -batch \
        -ex "set pagination off" \
        -ex "target remote 127.0.0.1:$GDB_PORT" \
        -ex "info registers" \
        -ex "detach" >"$GDB_LOG" 2>&1; then
        connected=1
        break
    fi
    sleep 0.5
done

if ((connected == 0)); then
    echo "ERROR: GDB could not attach to mGBA within ${STARTUP_TIMEOUT}s." >&2
    echo "--- mGBA log ---" >&2
    cat "$MGBA_LOG" >&2
    echo "--- GDB log ---" >&2
    cat "$GDB_LOG" >&2
    exit 1
fi

if ! grep -Eq '(^|[[:space:]])(r0|pc|cpsr)([[:space:]]|$)' "$GDB_LOG"; then
    echo "ERROR: GDB connected, but expected ARM register output was not found." >&2
    cat "$GDB_LOG" >&2
    exit 1
fi

echo "PASS: mGBA loaded the ROM and accepted a GDB remote session."
echo "PASS: GDB returned ARM register state."
