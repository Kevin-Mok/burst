#!/usr/bin/env bash
# End-to-end check for `burst clip`: real X11 selection via xdotool, then a
# 1-second ffmpeg x11grab recording to WebM plus a GIF transcode. Verifies the
# WebM's real video dimensions with ffprobe.
set -euo pipefail
cd "$(dirname "$0")/.."

BIN=./burst
if [ ! -x "$BIN" ]; then
    blood build burst.main -o "$BIN"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/burst-clip.XXXXXX")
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
wait_clip() {
    local i
    for i in $(seq 1 200); do
        kill -0 "$PID" 2>/dev/null || break
        sleep 0.1
    done
    if kill -0 "$PID" 2>/dev/null; then
        echo "clip did not finish within 20s" >&2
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

mkdir -p "$WORK"
"$BIN" clip --out "$WORK" --seconds 1 --fps 10 --gif >"$WORK/clip.stdout" 2>"$WORK/clip.stderr" &
PID=$!
sleep 0.6
xdotool mousemove --sync 2200 300
xdotool mousedown 1
xdotool mousemove --sync 2480 460
xdotool mouseup 1
wait_clip
code=$CODE
[ "$code" -eq 0 ] || { echo "clip exited $code" >&2; cat "$WORK/clip.stderr" >&2; exit 1; }

WEBM=$(find "$WORK" -maxdepth 1 -name 'clip-*.webm' -print -quit)
[ -n "$WEBM" ] || { echo "no clip-*.webm in $WORK" >&2; cat "$WORK/clip.stderr" >&2; exit 1; }
[ "$(stat -c %s "$WEBM")" -gt 1024 ] || { echo "webm is not larger than 1 KB: $WEBM" >&2; exit 1; }

GIF=$(find "$WORK" -maxdepth 1 -name 'clip-*.gif' -print -quit)
[ -n "$GIF" ] || { echo "no clip-*.gif in $WORK" >&2; cat "$WORK/clip.stderr" >&2; exit 1; }
[ "$(stat -c %s "$GIF")" -gt 1024 ] || { echo "gif is not larger than 1 KB: $GIF" >&2; exit 1; }

GOT=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$WEBM" | tr -d '\r')
[ "$GOT" = "280,160" ] || { echo "expected 280,160, got $GOT ($WEBM)" >&2; exit 1; }
grep -q "saved" "$WORK/clip.stdout" || { echo "stdout has no saved line" >&2; exit 1; }

echo "e2e clip: exit 0, $GOT webm + gif"
