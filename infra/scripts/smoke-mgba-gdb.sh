#!/usr/bin/env bash
set -Eeuo pipefail

if (($# < 1 || $# > 2)); then
    echo "Usage: $0 ROM_PATH [ELF_WITH_SYMBOLS]" >&2
    exit 2
fi

ROM_PATH="$(realpath -- "$1")"
ELF_PATH=""
if (($# == 2)); then
    ELF_PATH="$2"
    if [[ ! -f "$ELF_PATH" ]]; then
        echo "ERROR: ELF with debug symbols not found: $ELF_PATH" >&2
        exit 1
    fi
    ELF_PATH="$(realpath -- "$ELF_PATH")"
fi

GDB_PORT=2345
GDB_PORT_HEX=0929
MGBA_BIN="${MGBA_BIN:-/usr/games/mgba}"
GDB_BIN="${GDB_BIN:-gdb-multiarch}"
STARTUP_TIMEOUT="${MGBA_STARTUP_TIMEOUT:-30}"
CONNECT_TIMEOUT="${MGBA_GDB_CONNECT_TIMEOUT:-15}"
SKIP_PORT_CHECK="${MGBA_SKIP_GDB_PORT_CHECK:-0}"
HEADLESS_MODE="${MGBA_HEADLESS_MODE:-xvfb}"
DEBUG_SYMBOLS=(CalculateBaseDamage gBattleMoveDamage gBattleMons gBattleScripting)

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

launcher=()
case "$HEADLESS_MODE" in
    xvfb)
        if ! command -v xvfb-run >/dev/null 2>&1; then
            echo "ERROR: xvfb-run is required for MGBA_HEADLESS_MODE=xvfb." >&2
            echo "Install xvfb and xauth, or explicitly set MGBA_HEADLESS_MODE=dummy." >&2
            exit 1
        fi
        launcher=(xvfb-run -a --server-args="-screen 0 1024x768x24")
        ;;
    dummy)
        export SDL_VIDEODRIVER=dummy
        ;;
    *)
        echo "ERROR: unsupported MGBA_HEADLESS_MODE: $HEADLESS_MODE (use xvfb or dummy)." >&2
        exit 2
        ;;
esac
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"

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

# Collect process, socket, and emulator diagnostics without assuming that
# every mGBA build supports the same help output or that test doubles open TCP.
dump_diagnostics() {
    echo "--- mGBA launcher process ---" >&2
    if [[ -n "$MGBA_PID" ]]; then
        ps -o pid,ppid,stat,args -p "$MGBA_PID" >&2 || true
    fi
    echo "--- mGBA / Xvfb processes ---" >&2
    ps -eo pid,ppid,stat,args | grep -E '[m]gba|[X]vfb' >&2 || true
    echo "--- TCP entries for GDB port $GDB_PORT ---" >&2
    awk -v port=":$GDB_PORT_HEX" 'NR == 1 || $2 ~ (port "$") || $3 ~ (port "$")' /proc/net/tcp /proc/net/tcp6 >&2 || true
    if command -v ss >/dev/null 2>&1; then
        echo "--- ss listener details ---" >&2
        ss -ltnp 2>&1 | grep -E "(:|\\])$GDB_PORT([[:space:]]|$)" >&2 || true
    fi
    echo "--- mGBA log ---" >&2
    cat "$MGBA_LOG" >&2
    echo "--- GDB log ---" >&2
    cat "$GDB_LOG" >&2
}

echo "Starting mGBA SDL frontend in $HEADLESS_MODE mode with GDB remote port $GDB_PORT..."
"${launcher[@]}" "$MGBA_BIN" -g "$ROM_PATH" >"$MGBA_LOG" 2>&1 &
MGBA_PID=$!

gdb_args=(
    -q
    -nx
    -batch
)
if [[ -n "$ELF_PATH" ]]; then
    gdb_args+=(-ex "file $ELF_PATH")
fi
gdb_args+=(
    -ex "set architecture armv4t"
    -ex "set pagination off"
    -ex "target remote 127.0.0.1:$GDB_PORT"
    -ex "info registers"
)
if [[ -n "$ELF_PATH" ]]; then
    for symbol in "${DEBUG_SYMBOLS[@]}"; do
        gdb_args+=(-ex "info address $symbol")
    done
fi
# Do not issue an explicit detach: mGBA reports E07 for this command.
# GDB exits in batch mode after collecting the required state; cleanup stops mGBA.

# Wait until the mGBA GDB stub is listening before starting GDB.
# The stub is single-client; repeated short-lived GDB attempts can poison the session.
gdb_port_is_listening() {
    awk -v port=":0929" '$2 ~ (port "$") && $4 == "0A" { found = 1 } END { exit !found }' \
        /proc/net/tcp /proc/net/tcp6 2>/dev/null
}

deadline=$((SECONDS + STARTUP_TIMEOUT))
while [[ "$SKIP_PORT_CHECK" != "1" ]] && ! gdb_port_is_listening; do
    if ! kill -0 "$MGBA_PID" 2>/dev/null; then
        echo "ERROR: mGBA exited before opening GDB port $GDB_PORT." >&2
        dump_diagnostics
        exit 1
    fi
    if ((SECONDS >= deadline)); then
        echo "ERROR: mGBA did not open GDB port $GDB_PORT within ${STARTUP_TIMEOUT}s." >&2
        dump_diagnostics
        exit 1
    fi
    sleep 0.25
done

echo "Starting one GDB session with a ${CONNECT_TIMEOUT}s connection timeout..."
if ! timeout --signal=TERM --kill-after=2 "$CONNECT_TIMEOUT" "$GDB_BIN" "${gdb_args[@]}" >"$GDB_LOG" 2>&1; then
    echo "ERROR: GDB failed to complete its connection to mGBA on port $GDB_PORT." >&2
    dump_diagnostics
    exit 1
fi

if ! grep -Eq '(^|[[:space:]])(r0|pc|cpsr)([[:space:]]|$)' "$GDB_LOG"; then
    echo "ERROR: GDB connected, but expected ARM register output was not found." >&2
    cat "$GDB_LOG" >&2
    exit 1
fi

if [[ -n "$ELF_PATH" ]]; then
    for symbol in "${DEBUG_SYMBOLS[@]}"; do
        if ! grep -Eq "${symbol}.*(0x[0-9a-fA-F]+|function|static storage)" "$GDB_LOG"; then
            echo "ERROR: GDB could not resolve required debug symbol: $symbol" >&2
            cat "$GDB_LOG" >&2
            exit 1
        fi
    done
fi

echo "PASS: mGBA loaded the ROM and accepted a GDB remote session."
echo "PASS: GDB returned ARM register state."
if [[ -n "$ELF_PATH" ]]; then
    echo "PASS: GDB resolved all required battle debug symbols."
fi
