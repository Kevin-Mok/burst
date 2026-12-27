# Burst: snappy X11 region screenshot and animated clip in Blood

Burst replaces the Print-key `scrot`/`maim` region capture on this X11 i3
desktop with a Windows-Snipping-Tool-style frozen-screen selector: press the
key, pointer is grabbed in about a millisecond, drag a rectangle with a clear
dashed border, release to save a PNG and copy it to the clipboard. A second
verb, `burst clip`, records the dragged rectangle as WebM (optionally GIF).

## Verified facts on this machine (measured 2026-12-26)

- Session is X11 i3 (`XDG_SESSION_TYPE=x11`, `DISPLAY=:1`, picom running, Xorg as the user).
- Root is 7808x2160; Xinerama screens: DP-2 `2048,0 3840x2160`, DVI-D-0 `0,504 2048x1152`, HDMI-0 `5888,540 1920x1080`.
- X extensions present: MIT-SHM, SHAPE, XFIXES, XINERAMA, XInputExtension, RECORD, RENDER.
- Blood 0.0.23 at `blood` (Clang 19 as `clang-19`). `image` package
  (png_encode, straight RGBA `Image { w, h, pixels }`) is already in `package.lock`.
- Baseline: Print runs `a generic region screenshot script region` which execs `maim -s`. strace
  exec-to-GrabPointer for that path: 21.6, 45.2, 24.0 ms (3 runs).
- `scripts/latency.py` (verified) reports exec-to-first-GrabPointer from an strace trace.
- C probe: XOpenDisplay 0.4-2 ms; XShmGetImage 4K 29 ms, 1080p 9-12 ms, full root 60 ms;
  XShmPutImage 3840x30 strip 0.1-0.7 ms, 240x40 patch 0.2-0.6 ms.
- Blood probe (scratch build, not committed): grabbing on a 1x1 InputOnly window at
  (-10,-10) with cursor `0` reaches `grab + flush` in 0.9-1.3 ms after process start, and
  XFixesHideCursor costs nothing measurable. Xinerama pick returned monitor `2048,0`.
- **Trap: `XCreateFontCursor` and `XCreatePixmapCursor` cost 12-19 ms.** libX11 lazily loads
  libXcursor, queries RENDER and reads cursor themes. Burst never creates an X cursor; it
  hides the system pointer with XFixesHideCursor and draws its own crosshair.
- **Trap: mapping a fullscreen overlay then waiting on a round trip stalls 10-18 ms** on
  the server's first composite. The grab window is therefore separate (1x1 InputOnly), and
  the overlay is a plain 24-bit window (default visual, no ARGB) mapped without a background.
- First full 4K ShmPutImage + XSync on a fresh overlay: 32-42 ms (one-time, picom paint).
  Every later tile push is under 1 ms, so drag updates must push only dirty tiles.
- **Trap: `XImage.data` must equal the shmat address**, **`XShmSegmentInfo` is 32 bytes
  (`ShmSeg` is 8-byte `unsigned long`): shmseg, shmid, shmaddr, readOnly**, **`XImage` has
  no `yoffset`**, **`XineramaScreenInfo` is 12 bytes (i32 + 4 x i16)**. `x11.blood` already
  encodes the corrected layouts.
- Blood FFI rules confirmed: no `union` (events are `[u64; 24]` with accessor fns), no
  `const` parameter keyword, `mut` params of struct type cross to C only when every field is
  an integer/pointer-free value (no handle fields), only the `entry` main may `provide`
  extern services/`std.Unsafe`, path-prefixed declarations (`pub fn burst.geom.x`) need
  full-path references inside the same file, `const`/`region` are keywords.
- `x11.blood` (302 lines) is committed and `blood check` passes. It declares
  `bx.x11.Core`, `bx.x11.Shm`, `bx.x11.Ext`, `bx.x11.Libc`, `Event` accessors, constants.
- ffmpeg 6.1.1 has `x11grab` and `libvpx-vp9`. Verified:
  `ffmpeg -hide_banner -loglevel error -y -f x11grab -draw_mouse 0 -framerate 15 -video_size 320x240 -i :1+2200+200 -t 1 -c:v libvpx-vp9 -b:v 0 -crf 32 -pix_fmt yuv420p -an clip.webm`
  exits 0; GIF via `-vf "fps=10,scale=trunc(iw/2)*2:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse"` exits 0.
- `std.sys.Clock.wall() -> Timestamp`; `std.time.local(ts) -> DateTime` (needs `std.sys.Clock`,
  fails `IoError`); `std.time.format_civil(dt, "%F_%T")` gives `YYYY-MM-DD_HH:MM:SS`.
- X SHM release build writes `B,G,R,X` per pixel, stride `XImage.bytes_per_line`.

## Prior art

| Tool | What burst takes | What it rejects |
|---|---|---|
| ShareX (Windows/C#) | drag region, dashed-border feel, after-capture copy+save | uploader, editor, heavy framework |
| Windows Snipping Tool | frozen screen, dim outside selection, crosshair, instant drag | — |
| scrot (dreamer) / maim / slop | Print-key region replacement, `-s` selection | per-shot process spawn of sh/imlib; burst keeps maim in place for window shots |
| Peek (phw, archived) | drag rectangular area, record to WebM, optional GIF | GTK/window-as-frame; on i3 Peek records black without compositor |
| Blood `image` pkg | `png_encode` of RGBA `Image` | re-implementing PNG |

## Scope

In: `burst shot` (region PNG + clipboard + save), `burst clip` (region WebM, `--gif`),
i3 Print binding swap to burst, latency probe, docs.

Out: Wayland, window/active-window capture beyond existing maim path, annotation/editor,
upload, audio, mouse-click capture, scrolling capture, editing the config of other tools.

## Architecture

One binary, `main` dispatches on argv[1]. Modules:

- `x11.blood` (committed): libX11/Xext/Xinerama/Xfixes bindings and C records.
- `geom.blood`: pure rect math and dirty-tile planner.
- `frame.blood`: pure pixel compositor over the snapshot copy (dim, dashed border, crosshair, RGBA crop).
- `overlay.blood`: X11 resources: grab window, SHM snapshot, overlay window, SHM frame buffer, tile push.
- `shot.blood`: `shot` command: selection event loop, then write PNG + clipboard.
- `clip.blood`: `clip` command: reuse selection, then ffmpeg record + optional GIF.
- `output.blood`: folder/filename, PNG write, xclip copy, human messages.

Mouse and keys are grabbed on the 1x1 InputOnly `grabwin` (`owner_events=False`,
`pointer_mode=keyboard_mode=GrabModeAsync`) so every Motion/Button/Key event is delivered
to it with root coordinates. The overlay is a 24-bit InputOutput window covering the
selected monitor (`override_redirect=1`, no background pixel, mask `CWOverrideRedirect|CWEventMask`).
All drawing happens in one SHM frame buffer (copy of the snapshot); we never call X drawing
primitives. Every repaint recomposes a tile from the snapshot copy and pushes it with one
`XShmPutImage`.

## Shared conventions

- `namespace burst` in every file; top-level functions are `pub fn burst.<file>.<name>`.
- Only `pub fn main() -> u8 needs { std.sys.Stdio }` lives in `main.blood`. It does
  `provide { bx.x11.Core, bx.x11.Shm, bx.x11.Ext, bx.x11.Libc } { provide { std.Unsafe } { ... } }`
  and calls `burst.<cmd>.run(args)`. `run` returns the process exit code.
- Worker builds with `blood build burst.main -o ./burst` and runs `./burst ...` from repo root.
- stdout is only the final one-line result. Progress/warnings/usage go to stderr.
  Human stderr lines start with an emoji (`❗`, `⚠️`, `✅`); `--plain` (env `CLI_PLAIN=1` too)
  swaps emoji for plain ASCII (`ERROR:`, `WARN:`, `SAVED:`). Saved path is printed to stdout
  as `saved <path> <w>x<h>` (plain) or `✅ saved: <path> (<w>x<h>)`.
- Exit codes: `0` success, `1` I/O or encode failure, `2` bad usage or cancelled selection,
  `3` no display / no SHM / no Xinerama.
- Never call `XCreateFontCursor`, `XCreatePixmapCursor`, `XSetFont`, `XDrawString`, `XDrawRectangle`
  in capture paths. No libXcursor. No `XSync` inside the drag loop beyond one after a tile
  batch if needed; `flush` is enough.
- After `shmat`, immediately `shmctl(shmid, IPC_RMID, 0)` so a crash cannot leak segments.
  `defer` release in reverse order: overlay window, grabwin, SHM detach + destroy image,
  ungrab pointer/keyboard, XCloseDisplay.

## Cards (run in order, one at a time on the main checkout)

| Card | Owned files | Depends on | Done-check |
|---|---|---|---|
| `geom` | `geom.blood`, `geom_tests.blood` | — | `blood check && blood test geom.blood --engine vm` |
| `frame` | `frame.blood`, `frame_tests.blood` | geom | `blood check && blood test frame.blood --engine vm` |
| `shot` | `overlay.blood`, `shot.blood`, `output.blood`, `main.blood`, `scripts/e2e-shot.sh`, `README.md` | geom, frame | `blood check && blood test && bash scripts/e2e-shot.sh` |
| `clip` | `clip.blood`, `main.blood`, `scripts/e2e-clip.sh`, `README.md` | shot | `blood check && bash scripts/e2e-clip.sh` |
| `wire-i3` | `scripts/install.sh`, `README.md` | shot, clip | `bash scripts/install.sh && command -v burst && burst --help` |

Workers may not touch `x11.blood`, `package.blood`, `package.lock`, `plans/`, `prompts/`, or
`scripts/latency.py`. Report any needed change there instead of editing.

---

### Card `geom`

**Goal:** pure geometry and dirty-tile planning in `geom.blood`, proven by unit tests.

**Files:** `geom.blood`, `geom_tests.blood`. Forbidden: everything else.

**Contract** (`@derive(Copy, Eq, std.Show)` on `Rect`; namespace `burst`):

```blood
pub struct burst.geom.Rect { x: i32, y: i32, w: i32, h: i32 }
pub fn burst.geom.from_drag(ax: i32, ay: i32, bx: i32, by: i32) -> burst.geom.Rect  // normalized, w,h >= 0
pub fn burst.geom.clamp_to(r: burst.geom.Rect, mon: burst.geom.Rect) -> burst.geom.Rect // intersection with mon (mon.x/y usually 0,0)
pub fn burst.geom.valid_shot(r: burst.geom.Rect) -> bool // r.w >= 4 && r.h >= 4
pub fn burst.geom.hit_crosshair(px: i32, py: i32, mon: burst.geom.Rect) -> burst.geom.Rect // 15x15 box: x=px-7, y=py-7, w=15, h=15, clamped to mon
pub fn burst.geom.tiles(old: burst.geom.Rect, new: burst.geom.Rect, mon: burst.geom.Rect, tile: i32) -> Vec<[i32; 4]>
```

`tiles`: `[x, y, w, h]` rectangles in coordinates relative to `mon` origin (as implemented by card `geom`: root-local `sel` with `mon` at (0,0) gives local tiles), `tile` = tile edge
(e.g. 64; `tile <= 0` treated as 64), covering every tile that intersects the symmetric
difference of `old` and `new` where an empty rect (`w <= 0 || h <= 0`) means "no selection".
A tile is included when it overlaps `old` or `new` (within `mon`) and is not fully inside
the intersection of `old` and `new`. Output is finite, disjoint, row-major (top to bottom,
left to right), last column/row clipped to `mon`. `old`/`new` are assumed already clamped
to `mon` by the caller; if not, clamp them inside `tiles`.

**Steps:**
1. Write `geom_tests.blood` first: drag normalization (four quadrants), clamp, `valid_shot`
   boundary at 4, crosshair at `(0,0)` and at right edge of an 800x600 monitor, `tiles`:
   empty→empty = [], equal rects = [], old empty new `10,10,100,100` with tile 64 covers
   x in {0,64} and y in {0,64}; growth right edge adds only the newly covered column tiles;
   shrink removes only tiles outside new; all tiles lie inside mon and no tile is fully inside
   old∩new.
2. `blood test geom.blood` first for RED (`geom` is not a valid target in Blood 0.0.23; `--engine vm` forces a fresh run). Then implement until GREEN.
3. Finish with `blood check`.

**Done-check:** `blood check && blood test geom.blood --engine vm` exits 0, `passed=21`. (Observed in card `geom`: `listed=0 picked=21 executed=21 passed=21`, exit 0.)
**Commit:** `feat: add capture geometry and dirty-tile planner`

### Card `frame`

**Goal:** pure compositor that turns a snapshot BGRA copy into the displayed frame and
crops the final RGBA image.

**Files:** `frame.blood`, `frame_tests.blood`. Forbidden: everything else.

**Contract** (namespace `burst`; frame bytes are `[u8]` length `stride * mon.h`, pixel at
`y*stride + x*4` is `[B, G, R, X]`):

```blood
pub const burst.frame.DIM_NUM: u32 = 140  // out channel = (src * 140 + 128) / 256 for pixels outside selection
pub const burst.frame.BORDER_OUTER: i32 = 1 // 1px black solid line on the selection edge (inside selection)
pub const burst.frame.BORDER_INNER: i32 = 2 // 1px white dashed line at inset 1, dash [6 on, 4 off], phase starts at each edge's origin
pub const burst.frame.CROSSHAIR_ARM: i32 = 7 // 15px cross centred at pointer
pub fn burst.frame.compose_rect(src: []u8, stride: i64, mon_w: i32, mon_h: i32, out: []u8, rx: i32, ry: i32, rw: i32, rh: i32, sel_x: i32, sel_y: i32, sel_w: i32, sel_h: i32, cross_x: i32, cross_y: i32)
pub fn burst.frame.compose(src: []u8, stride: i64, mon_w: i32, mon_h: i32, out: []u8, sel_x: i32, sel_y: i32, sel_w: i32, sel_h: i32, cross_x: i32, cross_y: i32) // whole frame, cross_x < 0 means no crosshair
pub fn burst.frame.crop_rgba(src: []u8, stride: i64, x: i32, y: i32, w: i32, h: i32) -> Vec<u8>
```

`compose_rect` writes only pixels inside `(rx..rx+rw, ry..ry+rh)` clipped to the monitor,
reading `src` and writing `out` (full-size frame buffers). `compose` is `compose_rect`
over the whole monitor. A crosshair at `cross_x < 0` or outside the monitor is not drawn.
`sel_w == 0 || sel_h == 0` means no selection (whole frame dimmed; no border).
For each pixel: start from `src`; if inside `(sel_x..sel_x+sel_w, sel_y..sel_y+sel_h)` keep
original bytes, else write the dimmed B,G,R (X byte copied from src). Then, when a selection
exists, draw the border **inside** the selection rectangle: 1px black `(0,0,0)` at the
selection edge, 1px white `(255,255,255)` at inset 1 where the dash pattern is on.
Dash: for the top and bottom edges index from the left edge x; for left and right edges
index from the top edge y; `on = (idx % 10) < 6`. Corners: black wins (draw black after white).
Then draw the crosshair last, clipped to the frame: horizontal line y=cross_y at x in
cross_x-7..=cross_x+7, vertical line x=cross_x at y in cross_y-7..=cross_y+7; each arm is
1px white with 1px black above/below (horizontal) or left/right (vertical) for contrast.
`out` is always the full frame buffer (`stride * mon_h` bytes); `compose_rect` writes only
the requested rect, so tiles never recompose the whole monitor.

`crop_rgba`: returns `w*h*4` bytes, straight RGBA: `R=src[+2], G=src[+1], B=src[+0], A=255`.

**Steps:**
1. Tests first: 20x12 frame with known colours; no selection dims every byte by
   `(c*140+128)/256`; selection keeps interior exact; border pixel (sel_x,sel_y) black,
   inset-1 white where dash on and dimmed? (dash off positions show original/dim pixel:
   define: dash-off pixel is left as the previously computed value); crosshair pixels;
   crop RGBA channel order and alpha.
2. Implement to GREEN, then `blood check`.

**Done-check:** `blood check && blood test frame.blood --engine vm` exits 0, all tests passed.
**Commit:** `feat: composite dim, dashed border, crosshair, and RGBA crop`

### Card `shot`

**Goal:** `burst shot [--out DIR] [--no-copy] [--plain]` takes a region screenshot
end to end.

**Files:** `overlay.blood`, `shot.blood`, `output.blood`, `main.blood`,
`scripts/e2e-shot.sh`, `README.md`. Forbidden: `x11.blood`, `package.blood`, `geom.blood`,
`frame.blood`.

**Contract:**

- `main.blood`: `argv[0]` (from `std.os.args()`) `"shot"` → `burst.shot.run(args, opts)`,
  `"clip"` → `burst.clip.run(...)` (card `clip` adds this arm), anything else prints usage
  to stderr and returns 2. `--plain` may appear anywhere in args; also honor env `CLI_PLAIN=1`.
- `shot.run(args: Vec<str>, plain: bool) -> u8 needs { std.sys.Stdio, std.sys.Fs, std.sys.Process, std.sys.Env, std.sys.Clock, bx.x11.Core, bx.x11.Shm, bx.x11.Ext, bx.x11.Libc, std.Unsafe } fails { ... }`
- `overlay.open(plain) -> Result(overlay.Session, u8)` — `Session` holds display, monitor
  rect (root coords), grabwin, overlay, shm `XImage` + info + attached segment, snapshot
  buffer (`Vec<u8>` copied from SHM before the overlay maps), and `frame: Vec<u8>` of the
  same size. `overlay.open` steps: XOpenDisplay; pick Xinerama screen containing the
  pointer (`XQueryPointer` on root; fall back to first screen); create+map 1x1 InputOnly
  grabwin at `-10,-10` (mask `CWOverrideRedirect|CWEventMask`, class 2, depth 0, visual 0);
  `XGrabPointer(grabwin, 0, ButtonPress|ButtonRelease|PointerMotion, Async, Async, 0, 0, 0)`
  and `XGrabKeyboard(grabwin, 0, Async, Async, 0)` and flush **before** any snapshot or
  overlay work; XShmQueryExtension, XShmCreateImage(default visual of default screen, depth
  24, ZPixmap, w=mon.w, h=mon.h), shmget(IPC_PRIVATE, bpl*h, IPC_CREAT|0600), shmat,
  `im.data = addr`, attach, shmctl RMID, XShmGetImage(root, img, mon.x, mon.y), sync, copy
  bytes into `snapshot`; create overlay 24-bit InputOutput at mon.x,mon.y, size mon.w,mon.h,
  depth DefaultDepth, visual DefaultVisual, mask `CWOverrideRedirect|CWEventMask` (no
  background), map, `XFixesHideCursor(overlay)`, XCreateGC(overlay).
- `overlay.Session.paint(sel: Rect, cross: Rect)` — compose full frame from snapshot with
  background selection equal to the rectangle in `sel` (empty for none) and crosshair
  centred on `cross` (its 15x15 box; crosshair uses the box centre), then push the
  union of `geom.tiles(old_sel, new_sel, mon, 64)` and the tiles touched by old and new
  crosshair boxes. Full frame is pushed when `full` is requested. XShmPutImage per tile
  (`src_x=tile.x`, `dest_x=tile.x`, width `tile.w`, height `tile.h`), then flush.
  Implementation hint: keep `last_sel`, `last_cross` in the session; for each tile call
  `frame.compose_rect` on that tile's rect, then `XShmPutImage` the tile from `frame`
  (full-size buffer, `src_x=tile.x`, `src_y=tile.y`). Never compose the full monitor per
  motion event.
- Event loop in `shot.blood`: blocking `XNextEvent`; `MotionNotify` updates pointer
  (root minus monitor origin, clamped), selection = if dragging `clamp_to(from_drag(anchor, pointer), mon_local)` else empty,
  crosshair = `hit_crosshair(pointer.x, pointer.y, mon_local)`; repaint. `ButtonPress`
  button 1 sets anchor; button 3 cancels (exit 2). `ButtonRelease` button 1: if
  `valid_shot(sel)` finish, else exit 2. `KeyPress`: `XLookupKeysym(ev, 0)`: `XK_Escape`
  cancels; `XK_Return` finishes if valid. `Expose` repaints full. Other events ignored.
- Finish: capture `sel`; teardown X11 first (overlay, grabwin, SHM, ungrab, close); crop
  with `frame.crop_rgba(snapshot, stride, sel.x, sel.y, sel.w, sel.h)`, build
  `image.Image { w: sel.w.to_u32(), h: sel.h.to_u32(), pixels }`, `image.png_encode`.
- `output.blood`: `folder(args_out: Option<str>) -> str` = `--out` or
  `$HOME/Pictures/screenshots/desktop/unsorted` (create with `std.sys.Fs.make_dir_all`);
  filename `screenshot-<format_civil %F_%T>.png`; write PNG; unless `--no-copy`, spawn
  `xclip -selection clipboard -t image/png` via `std.sys.spawn_io` + `write_all(png)` +
  `close_stdin` + `wait`; xclip failure prints warning to stderr and does not change exit 0.
  Print the stdout line.
- `scripts/e2e-shot.sh`: builds (`blood build burst.main -o ./burst`), runs
  `./burst shot --out "$TMP" --no-copy` in the background, polls up to 2 s for the output
  of `xdotool search --class burst`? (override-redirect windows may not be searchable by
  class unless set; simpler: sleep 0.6), then
  `xdotool mousemove 2300 200 mousedown 1 mousemove 2400 250 mouseup 1`, waits, asserts
  exit 0 and a file matching `screenshot-*.png` whose size is 100x100 pixels (read PNG
  IHDR width/height bytes with `python3` or `file`), and that its dimensions equal
  `2400-2300` x `250-200`. Also a cancel case: Escape leaves no new file and exit 2.
  Trap to kill leftover `./burst` on failure; clean `$TMP`.

**Steps:**
1. Write `overlay.blood` first (helpers with a pure `parse`-free structure; no unit tests
   required beyond compile), then `shot.blood`, `output.blood`, `main.blood`.
2. `blood check`, then `blood build burst.main -o ./burst`.
3. Run manual: `./burst shot --no-copy` and drag; confirm `saved ...` line and PNG.
   Run `scripts/e2e-shot.sh` and make it pass.
4. Measure: `python3 scripts/latency.py --runs 5 -- ./burst shot` while no interaction is
   needed (the process blocks on grab, script times out after 1.5 s) — record median
   exec-to-grab. It must beat the maim baseline (21.6-45.2 ms) and stay under 15 ms in a
   quiet run; the original 6 ms figure ignored exec/loader time (in-process grab is ~1 ms).
5. Update `README.md` (usage, keys, exit codes, build).

**Done-check:** `blood check && blood test && bash scripts/e2e-shot.sh` exits 0;
`python3 scripts/latency.py --runs 5 -- ./burst shot` median exec_to_grab_ms below 15
(observed quiet: 8.06; maim baseline 24-45).
**Commit:** `feat: add burst shot region capture with overlay and clipboard`

**Recorded deviations (card `shot`)**: e2e drags `2300,200` to `2400,300` (100x100, matches the
plan's stated dimension; the earlier `2400,250` was a typo giving 100x50). `overlay.blood` adds
`burst.Shm`/`burst.Raw` extern wrappers over `@ptr mut info: [ShmInfo]` and owns `ShmInfo` in a
`Box`, because libXlib keeps the `ShmInfo` address inside the `XImage` after creation.

### Card `clip`

**Goal:** `burst clip [--out DIR] [--fps 15] [--seconds 5] [--gif] [--plain]` records the
dragged rectangle to WebM and optionally GIF.

**Files:** `clip.blood`, `main.blood`, `scripts/e2e-clip.sh`, `README.md`. Forbidden:
`x11.blood`, `package.blood`, `geom.blood`, `frame.blood`, `overlay.blood`, `shot.blood`,
`output.blood`.

**Contract:**

- Reuse the `shot` selector through a new public function in `shot.blood`? Forbidden to
  edit `shot.blood`; instead call `overlay.open` + run the same event loop. Factor the loop
  in `clip.blood` if `shot.blood` does not expose it — duplication of ~60 lines is allowed
  for this card; keep it minimal and identical in behavior (no clipboard, no PNG).
- After a valid release: teardown overlay/grab (unmap overlay before spawning ffmpeg so the
  recording never contains burst's own overlay), compute root coords `mon.x + sel.x`,
  `mon.y + sel.y`. Display string: `$DISPLAY` (default `:1`).
- Output folder: `--out` or `$HOME/Pictures/screenshots/clips`; file
  `clip-<format_civil %F_%T>.webm`; with `--gif` also the same stem `.gif` next to it.
- WebM command (exactly): `ffmpeg -hide_banner -loglevel error -y -f x11grab -draw_mouse 0 -framerate FPS -video_size WxH -i DISPLAY+X+Y -t SECONDS -c:v libvpx-vp9 -b:v 0 -crf 32 -pix_fmt yuv420p -an PATH`.
- GIF command (when `--gif`): `ffmpeg -hide_banner -loglevel error -y -i WEBM -vf fps=FPS2,scale=trunc(iw/2)*2:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse GIF`
  with `FPS2 = min(fps, 10)`.
- `--seconds` default 5, allowed 1..=300; `--fps` default 15, allowed 1..=60; invalid → exit 2.
- While ffmpeg runs print one progress line per second to stderr:
  `● recording 3/5s` (plain `recording 3/5s`), then on success stdout
  `saved <path> <w>x<h> <seconds>s` (emoji prefix ✅ in human mode). Cancelled selection → exit 2, no files.
- `scripts/e2e-clip.sh`: build if `./burst` missing; launch `./burst clip --out "$TMP" --seconds 1 --fps 10 --gif` in background; sleep 0.6; drag from `2200 300` to `2480 460` with xdotool (mouse down/move/up); wait up to 20 s; assert exit 0, a `clip-*.webm` exists and is > 1 KB, a `clip-*.gif` exists and is > 1 KB; verify with `ffprobe` (or `file`) that webm video dimensions are 280x160.

**Steps:** tests via script; manual run once; update README with clip usage and limitations
(recording stops after `--seconds`; no global stop hotkey yet).

**Done-check:** `blood check && bash scripts/e2e-clip.sh` exits 0.
**Commit:** `feat: add burst clip rectangle recording to WebM and GIF`

### Card `wire-i3`

**Goal:** installable binary; dotfiles repo binding is done by the orchestrator afterwards so
unrelated dirty files there are never staged.

**Files:** `scripts/install.sh`, `README.md`. Forbidden: dotfiles repo, `plans/`, everything else.

**Steps:**
1. `scripts/install.sh` (`set -euo pipefail`, executable): require `blood`, build
   `blood build burst.main -o ./burst`, verify `./burst` exists, `mkdir -p "$HOME/.local/bin"`,
   `install -m 0755 ./burst "$HOME/.local/bin/burst"`, print `installed: $HOME/.local/bin/burst`
   (plain, e2e-friendly), run `"$HOME/.local/bin/burst" --help >/dev/null 2>&1` and exit 0.
   Idempotent. Working directory = repo root regardless of where it is called from.
2. `README.md`: add an Install section (`bash scripts/install.sh`, binary at
   `~/.local/bin/burst`; i3 binding `bindsym Print --release exec --no-startup-id ~/.local/bin/burst shot`
   and `bindsym Shift+Print --release exec --no-startup-id ~/.local/bin/burst clip`).
3. Run `bash scripts/install.sh` and the done-check.

**Done-check:** `bash scripts/install.sh && command -v burst && burst --help` exits 0 and prints the usage.
**Commit:** `feat: install burst binary and wire Print key`

**Orchestrator follow-up (not a worker card):** edit only line 137 of
`the i3 config template` (`a generic region screenshot script region` →
`~/.local/bin/burst shot`), add `bindsym Shift+Print --release exec --no-startup-id ~/.local/bin/burst clip`,
stage only that file among the existing dirty files, commit/push in dotfiles repo, run
`fish -c refresh-config`, `i3-msg reload`, and verify `grep burst ~/.config/i3/config`.

### Card `border-outside`

**Goal:** the selection border surrounds the captured area from outside, so nothing inside the
selection rectangle is overdrawn and the saved PNG equals exactly the interior of the box.

**Files:** `frame.blood`, `frame_tests.blood`, `geom.blood`, `geom_tests.blood`, `overlay.blood`, `README.md`.
Forbidden: other files, `plans/`.

**Contract:**
- `frame.blood`: selection interior `[sel_x, sel_x+sel_w) x [sel_y, sel_y+sel_h)` is copied from `src`
  byte-for-byte; no border, crosshair or dim may modify it. Border band lies outside:
  white dashed line 1 px outside each edge at x = `sel_x-1` and `sel_x+sel_w`, y = `sel_y-1` and
  `sel_y+sel_h`; black 1 px solid outline 2 px outside: x = `sel_x-2`, `sel_x+sel_w+1`,
  y = `sel_y-2`, `sel_y+sel_h+1`. Dash: on when `(idx % 10) < 6`, idx from `sel_x` for top/bottom,
  from `sel_y` for left/right. Corners and pixels beyond the monitor clip via compose_rect bounds.
  Crosshair unchanged (drawn last; it can overlap the border only at the pointer).
- `geom.blood`: add `pub fn burst.geom.grow(r: Rect, by: i32) -> Rect`: empty stays empty
  (`is_empty(r)` -> same empty rect); otherwise `{x: r.x - by, y: r.y - by, w: r.w + 2*by, h: r.h + 2*by}`.
- `overlay.blood` `paint`: selection dirty tiles use `geom.tiles(geom.grow(s.last_sel, 2), geom.grow(sel, 2), mon, 64)`
  so the outside border band is erased and repainted on every motion.

**Steps:** update `frame_tests.blood` first (RED: interior overdraw tests fail), implement border
outward, update geom tests + grow, update overlay, rebuild `./burst`, run `bash scripts/e2e-shot.sh`,
and do a visual check: while dragging, capture the desktop with `maim --hidecursor` and assert the
pixel 1 inside the selection edge equals the same pixel before the drag (no border inside), and
the white dash sits outside the selection edge. Update README (border sits outside the saved area).

**Done-check:** `blood check && blood test frame.blood --engine vm && blood test geom.blood --engine vm && bash scripts/e2e-shot.sh`
exits 0; plus repeat the `maim --hidecursor` check.
**Commit:** `fix: draw the selection border outside the captured area`

---

## Risks and notes

- Clipboard ownership lives in `xclip` child; it must outlive burst. `std.sys.spawn_io` +
  `wait` is enough (xclip forks to background on its own).
- picom must keep running for overlay correctness; without it the override-redirect overlay
  still draws (no compositor needed since 24-bit and opaque frame).
- Negative monitor offsets: Xinerama coordinates can be negative relative to root on some
  layouts; all rect math is i32 root-relative. Current monitors have non-negative origin.
- `blood test` skips untested `main`; e2e scripts are the check for X11 paths.
- i3 reload requires user's session; card `wire-i3` applies it live with `refresh-config`.

## Worker prompt

Shared template in `prompts/burst-cards.md` (metaprompt eight sections, `{{card_id}}` etc.).
Launch: `card runner plans/burst-capture.md <card-id>` (one at a time, in card order).


## Progress

- [x] `geom` — `ba8e7db`; 21/21 tests, `blood check` ok; tiles rule = push tile iff its intersection with old differs from its intersection with new; tiles are `mon`-relative.
- [x] `frame` — `ca529a7`; 14/14 tests, `blood check` ok.
- [x] `shot` — `e717e46`; `blood check`, 35 tests, `scripts/e2e-shot.sh` pass; exec-to-grab median 8.06 ms under `scripts/latency.py` in a quiet rerun (7.25-22.56 ms), vs maim baseline 21.6-45.2 ms. Worker's first run showed 125-563 ms during machine contention; reproduced quiet.
- [x] `clip` — `95e6d54`; `blood check`, `scripts/e2e-clip.sh` (`280,160 webm + gif`) and `scripts/e2e-shot.sh` pass; odd 101x101 drag verified OK (ffprobe `101,101`, exit 0), so the worker's yuv420p worry did not reproduce; 200 ms pause after overlay close keeps burst out of the first frame.
- [x] `border-outside` — (superseded by `border-in-png`: user wants the dotted border in the final image)
- [x] `border-in-png` — border inside the selection in preview, and saved PNG is cropped from the same composed selection (`frame.finish_rgba`) so the black edge + white dash are baked into the PNG; crosshair excluded. `blood test` 40 passed; e2e shot/clip pass; live 160x120 drag: saved PNG vs held-drag preview 0 differing pixels of 19200, corner black, inset dash white. Installed 19:09. `8a64fc4`; border now outside selection (white dash 1px out, black outline 2px out), interior byte-exact; `blood test` 39 passed; `scripts/e2e-shot.sh` and `scripts/e2e-clip.sh` pass; installed binary rebuilt 18:41. Live hold-drag check: inside edge pixel (2300,200) stayed `201,202,207` (same as before drag); dash at x=2299, black ring x=2298; saved PNG equals pre-drag interior (13 differing bytes during drag were a live cursor blink, not border).
- [x] `wire-i3` — `75df594` + fix `d1e963c` (`--help`/`-h` exit 0, README, install smoke check). Live: `Print` runs `burst shot` (saved 120x80 PNG to `~/Pictures/screenshots/desktop/unsorted`, clipboard target `image/png`); `Shift+Print` runs `burst clip` (new VP9 100x80 WebM in `~/Pictures/screenshots/clips`). `Mod1+Print` was swallowed before i3 (throwaway touch bindings proved Mod1+Print dead, Shift+Print and Mod4+Print fire), so clip binds to `Shift+Print`.

## Evidence

- `geom`: `blood test geom.blood --engine vm` → `picked=21 passed=21 failed=0`, exit 0; `blood check` → `ok: check`.
- `frame`: `blood test frame.blood --engine vm` → `picked=14 passed=14 failed=0`, exit 0; `blood check` → `ok: check`.
- `shot`: `blood check`; `bash scripts/e2e-shot.sh` → `e2e shot: exit 0, 100 100 png, escape exit 2`; `scripts/latency.py --runs 5 -- ./burst shot` → `exec_to_grab_ms` 7.25-22.56, median 8.06 (maim baseline 21.6-45.2).
- `clip`: `blood check`; `scripts/e2e-clip.sh` → `e2e clip: exit 0, 280,160 webm + gif`; odd 101x101 drag → exit 0, ffprobe `101,101`.
- `border-outside`: `blood check`; `blood test` → `passed=39`; `bash scripts/e2e-shot.sh` → exit 0; `bash scripts/e2e-clip.sh` → exit 0; live `maim --hidecursor` hold-drag: selection edge pixel unchanged, white dash outside at x=sel_x-1, black ring x=sel_x-2; saved PNG interior equals pre-drag crop.
- `border-ghost`: overlay repaints old/new 2px border bands explicitly; aligned-edge drag (selection right edge on 64px tile boundary) verified no stale line at old edge.
- `wire-i3`: `bash scripts/install.sh && command -v burst && burst --help` → exit 0; `blood test` → `passed=35`; live i3 Print → PNG 120x80 + clipboard `image/png`; live i3 Shift+Print → WebM vp9 100x80. The host dotfiles repo binding change is outside this repository.

## Shot pitfalls (verified in scratch probes)

- `bx.x11.Core.next_event(d, mut ev)` fills `bx.x11.Event`; use `ev.ev_type()`, `ev.x_root()`, `ev.y_root()`, `ev.button()`, `ev.window()`; `bx.x11.Core.lookup_keysym(ev, 0)` returns the keysym (`bx.x11.XK_ESCAPE` etc.).
- Overlay window: `WindowAttrs { override_redirect: 1, event_mask: 32768 }`, mask `2560` (`CWOverrideRedirect|CWEventMask`), depth `DefaultDepth`, visual `DefaultVisual`; 24-bit. No `XMatchVisualInfo`, no ARGB.
- SHM snapshot: `Shm.create_image(d, visual, 24, 2, 0, mut info, w, h)`; `im = img.read()`; `shmid = Libc.shmget(0, size, 896)`; `addr = Libc.shmat(shmid, 0, 0)`; `Libc.shmctl(shmid, 0, 0)` (RMID) right after; set `im.data = addr`; `img.write(im)`; set `info.shmid`, `info.shmaddr = addr`, `info.shmseg = 0`; `Shm.attach(d, mut info)`; then `Shm.get_image(d, root, img, mon_x, mon_y, 0xFFFFFFFFFFFFFFFFu64)`; `Core.sync(d, 0)`. Copy pixels with `std.slice.copy_bytes(mut snapshot_vec, view)` or read `bytes_per_line * h` bytes from `addr` via `std.ffi.MutPtr.from_raw<u8>(addr)` + a loop or `Libc.memcpy(mut dst_slice, std.ffi.Ptr.from_raw<u8>(addr), n)`.
- Frame buffers: keep two Blood `Vec<u8>` buffers, `snapshot` and `frame` (stride = snapshot `XImage.bytes_per_line`, size stride*h). One SHM segment + `XImage` (`snap_img`) for `XShmGetImage`, and a second SHM segment + `XImage` (`frame_img`, same visual/depth/size) for display. To push a tile `[x,y,w,h]`: for each row `r` in 0..h copy `w*4` bytes from `frame` at `(y+r)*stride + x*4` into `frame_addr + (y+r)*bpl + x*4` with `Libc.memcpy` (tile row copies, never whole-frame per motion), then `Shm.put_image(d, overlay, gc, frame_img, x, y, x, y, w, h, 0)`; flush once after the batch. For a full repaint copy all `stride*h` bytes first.
- Xinerama `ScreenInfo` fields are `i16` (`sc.x.to_i32()`), pointer freed with `Core.free(screens.raw())`.
- XShape/XFixes are already bound: `Ext.shape_query_extension`, `Ext.fixes_hide_cursor(d, overlay)`.
