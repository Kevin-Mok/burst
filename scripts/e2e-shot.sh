#!/usr/bin/env bash
# End-to-end check for `burst shot`: real X11 grab, real drag via xdotool, PNG
# dimensions read from the file bytes, plus Escape cancellation.
set -euo pipefail
cd "$(dirname "$0")/.."

BIN=./burst
if [ ! -x "$BIN" ]; then
    blood build burst.main -o "$BIN"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/burst-shot.XXXXXX")
PID=""
cleanup() {
    if [ -n "$PID" ]; then
        kill "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

CODE=0
wait_shot() {
    local i
    for i in $(seq 1 100); do
        kill -0 "$PID" 2>/dev/null || break
        sleep 0.1
    done
    if kill -0 "$PID" 2>/dev/null; then
        echo "shot did not finish within 10s" >&2
        kill "$PID" 2>/dev/null || true
        CODE=1
        PID=""
        return 0
    fi
    set +e
    wait "$PID"
    CODE=$?
    set -e
    PID=""
}

dims() {
    python3 - "$1" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read(24)
assert d[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
w, h = struct.unpack(">II", d[16:24])
print(w, h)
PY
}

mkdir -p "$WORK/shot"
"$BIN" shot --out "$WORK/shot" --no-copy >"$WORK/shot.stdout" 2>"$WORK/shot.stderr" &
PID=$!
sleep 0.6
xdotool mousemove --sync 2300 200
xdotool mousedown 1
xdotool mousemove --sync 2400 300
xdotool mouseup 1
wait_shot
code=$CODE
[ "$code" -eq 0 ] || { echo "shot exited $code" >&2; cat "$WORK/shot.stderr" >&2; exit 1; }
FILE=$(find "$WORK/shot" -maxdepth 1 -name 'screenshot-*.png' -print -quit)
[ -n "$FILE" ] || { echo "no screenshot-*.png in $WORK/shot" >&2; exit 1; }
GOT=$(dims "$FILE")
[ "$GOT" = "100 100" ] || { echo "expected 100 100, got $GOT ($FILE)" >&2; exit 1; }
grep -q "saved" "$WORK/shot.stdout" || { echo "stdout has no saved line" >&2; exit 1; }

mkdir -p "$WORK/cancel"
"$BIN" shot --out "$WORK/cancel" --no-copy >"$WORK/cancel.stdout" 2>"$WORK/cancel.stderr" &
PID=$!
sleep 0.6
xdotool key Escape
wait_shot
code=$CODE
[ "$code" -eq 2 ] || { echo "cancel exited $code, expected 2" >&2; cat "$WORK/cancel.stderr" >&2; exit 1; }
[ -z "$(find "$WORK/cancel" -maxdepth 1 -name 'screenshot-*.png' -print -quit)" ] || {
    echo "cancel left a screenshot behind" >&2
    exit 1
}

echo "e2e shot: exit 0, $GOT png, escape exit 2"
