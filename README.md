# burst

Fast X11 region capture for Linux: drag a rectangle on the frozen screen and get
a PNG plus a clipboard copy, with a dashed border, dimmed surroundings, and a
drawn crosshair instead of the system pointer.

## Build

Needs Blood `0.0.23`, `libX11`, `libXext`, `libXinerama`, `libXfixes`, and at
runtime `xclip` (clipboard) plus `xdotool` and `maim` for the e2e check.

```sh
blood pkg lock
blood build burst.main -o ./burst
./burst shot
```

`x11.blood` holds the C bindings (field layouts verified against
`/usr/include/X11`). `scripts/latency.py` measures exec-to-grab latency.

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
crosshair are composed from that snapshot (`frame.blood`, `overlay.blood`).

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

`burst clip` is the next card (`clip.blood`); this build answers it with the
usage line and exit 2.
