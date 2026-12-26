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

# Smoke check: `--help` must print the usage banner and exit 0.
HELP_EXIT=0
USAGE_OUT=$("$DEST" --help 2>&1) || HELP_EXIT=$?
if [ "$HELP_EXIT" -ne 0 ]; then
    echo "ERROR: installed binary's --help exited $HELP_EXIT, expected 0" >&2
    exit 1
fi
case "$USAGE_OUT" in
    *"usage: burst"*) ;;
    *)
        echo "ERROR: installed binary did not print its usage line" >&2
        exit 1
        ;;
esac

echo "installed: $DEST"
