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
MGBA_HELP="$TMP_DIR/mgba-help.txt"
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

# Fail early if this package was built without mGBA's optional GDB stub.
"$MGBA_BIN" --help >"$MGBA_HELP" 2>&1 || true
if ! grep -Eq -- '(^|[[:space:]])-g([,[:space:]]|$)|--gdb' "$MGBA_HELP"; then
    echo "ERROR: this mGBA executable does not advertise GDB-stub support (-g/--gdb)." >&2
    echo "--- mGBA help ---" >&2
    cat "$MGBA_HELP" >&2
    exit 1
fi

# /proc/net/tcp reports LISTEN as state 0A; 2345 decimal is 0929 hex.
gdb_port_is_listening() {
    awk -v port=":$GDB_PORT_HEX" '$2 ~ (port "$") && $4 == "0A" { found = 1 } END { exit !found }' \
        /proc/net/tcp /proc/net/tcp6 2>/dev/null
}

dump_diagnostics() {
    echo "--- mGBA process ---" >&2
    if [[ -n "$MGBA_PID" ]]; then
        ps -o pid,ppid,stat,args -p "$MGBA_PID" >&2 || true
        ps -eo pid,ppid,stat,args | grep -E '[m]gba|[X]vfb' >&2 || true
    fi
    echo "--- TCP listeners on GDB port $GDB_PORT ---" >&2
    awk -v port=":$GDB_PORT_HEX" 'NR == 1 || $2 ~ (port "$")' /proc/net/tcp /proc/net/tcp6 >&2 || true
    echo "--- mGBA log ---" >&2
    cat "$MGBA_LOG" >&2
    echo "--- mGBA help ---" >&2
    cat "$MGBA_HELP" >&2
    echo "--- GDB log ---" >&2
    cat "$GDB_LOG" >&2
}

echo "Starting mGBA SDL frontend in $HEADLESS_MODE mode with GDB remote port $GDB_PORT..."
"${launcher[@]}" "$MGBA_BIN" -g -l 15 "$ROM_PATH" >"$MGBA_LOG" 2>&1 &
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
gdb_args+=(-ex "detach")

deadline=$((SECONDS + STARTUP_TIMEOUT))
connected=0

while ((SECONDS < deadline)); do
    if ! kill -0 "$MGBA_PID" 2>/dev/null; then
        echo "ERROR: mGBA launcher exited before accepting a debugger connection." >&2
        dump_diagnostics
        exit 1
    fi

    process_state="$(ps -o stat= -p "$MGBA_PID" 2>/dev/null | tr -d '[:space:]' || true)"
    if [[ "$process_state" == Z* || "$process_state" == X* ]]; then
        echo "ERROR: mGBA launcher became a zombie/exited process before GDB connected." >&2
        dump_diagnostics
        exit 1
    fi

    if gdb_port_is_listening; then
        if timeout 5 "$GDB_BIN" "${gdb_args[@]}" >"$GDB_LOG" 2>&1; then
            connected=1
            break
        fi
    fi
    sleep 0.5
done

if ((connected == 0)); then
    echo "ERROR: mGBA did not provide a usable GDB connection on port $GDB_PORT within ${STARTUP_TIMEOUT}s." >&2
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
