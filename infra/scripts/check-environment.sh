#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
REQUIRE_AGBCC=0
BUILD_TOOLS=0

for arg in "$@"; do
    case "$arg" in
        --require-agbcc) REQUIRE_AGBCC=1 ;;
        --build-tools) BUILD_TOOLS=1 ;;
        *)
            echo "Usage: $0 [--require-agbcc] [--build-tools]" >&2
            exit 2
            ;;
    esac
done

required_commands=(
    git make gcc g++ perl python3 pkg-config gdb-multiarch
    arm-none-eabi-gcc arm-none-eabi-cpp arm-none-eabi-as arm-none-eabi-ar
    arm-none-eabi-ld arm-none-eabi-objcopy arm-none-eabi-objdump
    mgba
)

missing=()
for command_name in "${required_commands[@]}"; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
        missing+=("$command_name")
    else
        echo "OK command: $command_name"
    fi
done

if command -v pkg-config >/dev/null 2>&1; then
    if pkg-config --exists libpng; then
        echo "OK libpng: $(pkg-config --modversion libpng)"
    else
        echo "MISSING development library: libpng" >&2
        missing+=("libpng-dev")
    fi
fi

if command -v python3 >/dev/null 2>&1; then
    if ! python3 - <<'PY'
import importlib
import sys

modules = ("pytest", "hypothesis", "capstone", "elftools", "construct", "unicorn", "lief", "PIL")
missing = []
for name in modules:
    try:
        importlib.import_module(name)
        print(f"OK Python module: {name}")
    except Exception:
        missing.append(name)

if missing:
    print("MISSING Python modules: " + ", ".join(missing), file=sys.stderr)
    sys.exit(1)
PY
    then
        missing+=("Python analysis modules")
    fi
fi

if ((REQUIRE_AGBCC)); then
    for binary in agbcc old_agbcc agbcc_arm; do
        if [[ ! -x "$REPO_ROOT/tools/agbcc/bin/$binary" ]]; then
            echo "MISSING agbcc executable: tools/agbcc/bin/$binary" >&2
            missing+=("tools/agbcc/bin/$binary")
        else
            echo "OK agbcc executable: $binary"
        fi
    done
elif [[ ! -x "$REPO_ROOT/tools/agbcc/bin/agbcc" ]]; then
    echo "NOTICE: agbcc is not installed; run infra/scripts/bootstrap-agbcc.sh for legacy builds."
fi

if ((BUILD_TOOLS)); then
    make -C "$REPO_ROOT" -j"${BUILD_JOBS:-2}" tools
fi

if (("${#missing[@]}" > 0)); then
    echo "Environment check FAILED." >&2
    exit 1
fi

echo "Environment check passed."
