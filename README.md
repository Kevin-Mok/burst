# burst

Fast X11 region capture for Linux: drag a rectangle on the frozen screen and get
a PNG plus a clipboard copy, with a dashed border, dimmed surroundings, and a
drawn crosshair instead of the system pointer.

## Build

Needs Blood `0.0.23`, `libX11`, `libXext`, `libXinerama`, `libXfixes`, and at
runtime `xclip` (clipboard), `ffmpeg` (clip recording and GIF), plus `xdotool`,
`maim`, and `ffprobe` for the e2e checks.

```sh
blood pkg lock
blood build burst.main -o ./burst
./burst shot
```

`x11.blood` holds the C bindings (field layouts verified against
`/usr/include/X11`). `scripts/latency.py` measures exec-to-grab latency.

## Install

```sh
bash scripts/install.sh
```

Builds `burst.main` and installs the result as `~/.local/bin/burst` (mode `0755`).
The script works from any directory, is safe to re-run, and fails if `blood` is
missing or the installed binary's `--help` does not print the usage banner and
exit `0`. `~/.local/bin`
is on `PATH` here, so `command -v burst` resolves; i3 exec uses the absolute
path. `burst --help` (and `burst -h`) prints
`usage: burst <shot|clip> [options]` on stderr and exits `0`; only genuinely
unknown verbs exit `2`.

### i3 binding

In dotfiles repo, `dot_config/i3/config.tmpl`:

```i3config
bindsym Print --release exec --no-startup-id ~/.local/bin/burst shot
bindsym Shift+Print --release exec --no-startup-id ~/.local/bin/burst clip
```

`--release` runs burst on key release, matching the existing `screenshot script`
bindings. `Shift+Print` records a clip. `Mod1+Print` (`$mod` is Mod1 here) never reached i3 in
live testing, so `Shift+Print` is used. Window capture (`Control+Print`, `Control+p`) stays on
`a generic region screenshot script`.
Apply with `refresh-config` (or a manual copy of the template) and `i3-msg reload`.

## shot

```sh
burst shot [--out DIR] [--no-copy] [--plain]
```

Press the key, drag a rectangle, release: the region is saved as
`screenshot-YYYY-MM-DD_HH:MM:SS.png` and copied to the clipboard. The default
folder is `$HOME/Pictures/screenshots/desktop/unsorted`; `--out` overrides it and
`--no-copy` skips `xclip`. A rectangle smaller than 4x4 is rejected.

Keys while selecting:

| Input | Action |
|---|---|
| Left drag | Select the rectangle; motion repaints only dirty 64px tiles |
| Release | Save when the rectangle is valid |
| Return | Save the current valid rectangle |
| Escape or right click | Cancel, exit 2 |

The pointer and keyboard are grabbed about a millisecond after the display
connection opens, before the screen snapshot and overlay work, so the drag never
waits on capture. The screen is frozen once; dimming, the dashed border, and the
crosshair are composed from that snapshot (`frame.blood`, `overlay.blood`). The
saved PNG is cropped from that same composed selection (without the crosshair):
the black 1px edge and the white dashed inset border visible while dragging are
baked into the final image, so the PNG matches the box you dragged.

stdout carries exactly one line:

```text
✅ saved: ~/Pictures/screenshots/desktop/unsorted/screenshot-2026-12-26_17:26:48.png (100x100)
```

`--plain` (or `CLI_PLAIN=1`) writes `saved <path> <w>x<h>` and prefixes stderr
with `ERROR:`/`WARN:` instead of emoji.

Exit codes: `0` saved, `1` PNG/file/clipboard-write failure, `2` bad usage or
cancelled selection, `3` no display, SHM, or input grab.

### End-to-end check

```sh
bash scripts/e2e-shot.sh
```

Builds if needed, drags `2300,200 -> 2400,300` with xdotool, reads the PNG IHDR
width and height from the file bytes (expects `100 100`), then checks that Escape
exits 2 and leaves no file. Run it on the live `:1` desktop; it moves the pointer.

### Latency

```sh
python3 scripts/latency.py --runs 5 -- ./burst shot
```

`exec_to_grab_ms` is exec-to-first-`XGrabPointer` from an strace trace. On a quiet
server the grab adds about 1 ms after the X connection handshake; the absolute
number tracks how fast the X server answers `XOpenDisplay`'s setup round trips,
so a busy server raises it for every client (the scratch probe included).

## clip

```sh
burst clip [--out DIR] [--fps N] [--seconds N] [--gif] [--plain]
```

Drag the same frozen-screen rectangle, release, and burst records that screen
region with `ffmpeg`'s `x11grab` for `--seconds` (default 5, 1..300) at `--fps`
(default 15, 1..60). The result is
`clip-YYYY-MM-DD_HH:MM:SS.webm` (VP9, CRF 32, no audio) in
`$HOME/Pictures/screenshots/clips`, or `--out DIR`. `--gif` additionally writes a
same-stem `.gif` with a generated palette at `min(fps, 10)` frames per second.

Selection keys are the same as `shot` (left drag, release or Return, Escape or
right click to cancel). The overlay is unmapped before ffmpeg starts, so the
recording never contains burst's dashed border or crosshair. While recording,
stderr gets one line per second:

```text
● recording 3/5s
```

stdout carries exactly one result line:

```text
✅ saved: ~/Pictures/screenshots/clips/clip-2026-12-26_17:37:49.webm (120x80) 1s
```

`--plain` (or `CLI_PLAIN=1`) writes `saved <path> <w>x<h> <seconds>s` and uses
`ERROR:`/`WARN:` on stderr. Recording stops after `--seconds`; there is no global
stop hotkey yet, and a cancelled selection writes no files.

### End-to-end check

```sh
bash scripts/e2e-clip.sh
```

Builds if needed, drags `2200,300 -> 2480,460` with xdotool, records 1 second at
10 fps with `--gif`, then asserts both files exist and exceed 1 KB and that
`ffprobe` reports the WebM as `280,160`. Run it on the live `:1` desktop; it moves
the pointer.
