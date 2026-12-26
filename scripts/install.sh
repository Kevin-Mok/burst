#!/usr/bin/env bash
# Build burst and install the binary into ~/.local/bin so i3 and the shell can
# call it. Safe to re-run: it always rebuilds and replaces the installed copy.
set -euo pipefail
cd "$(dirname "$0")/.."

DEST="${HOME}/.local/bin/burst"

if ! command -v blood >/dev/null 2>&1; then
    echo "ERROR: blood 0.0.23 is required but not on PATH" >&2
    exit 1
fi

blood build burst.main -o ./burst

if [ ! -x ./burst ]; then
    echo "ERROR: the build did not produce ./burst" >&2
    exit 1
fi

mkdir -p "$(dirname "$DEST")"
install -m 0755 ./burst "$DEST"

# Smoke check: the installed binary must print its usage banner. Unknown verbs
# currently exit 2 from main.blood, so the exit code is tolerated but the text
# is not.
USAGE_OUT=$("$DEST" --help 2>&1 || true)
case "$USAGE_OUT" in
    *"usage: burst"*) ;;
    *)
        echo "ERROR: installed binary did not print its usage line" >&2
        exit 1
        ;;
esac

echo "installed: $DEST"
