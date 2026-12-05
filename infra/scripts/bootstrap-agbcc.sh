#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
AGBCC_REPOSITORY="${AGBCC_REPOSITORY:-https://github.com/pret/agbcc.git}"
AGBCC_COMMIT="${AGBCC_COMMIT:-da598c1d918402c42c0c0d7128ba14567f3175e9}"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

command -v git >/dev/null 2>&1 || {
    echo "ERROR: git is required to install agbcc." >&2
    exit 1
}

echo "Cloning agbcc source..."
git clone --quiet "$AGBCC_REPOSITORY" "$TMP_ROOT/agbcc"
git -C "$TMP_ROOT/agbcc" checkout --quiet --detach "$AGBCC_COMMIT"

echo "Building agbcc at commit $AGBCC_COMMIT..."
(
    cd "$TMP_ROOT/agbcc"
    ./build.sh
    ./install.sh "$REPO_ROOT"
)

for binary in agbcc old_agbcc agbcc_arm; do
    if [[ ! -x "$REPO_ROOT/tools/agbcc/bin/$binary" ]]; then
        echo "ERROR: expected executable not found: tools/agbcc/bin/$binary" >&2
        exit 1
    fi
done

echo "agbcc installed in tools/agbcc (ignored by Git)."
