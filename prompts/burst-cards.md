# Burst worker prompt

## Target

Implement one card of `plans/burst-capture.md` in `~/coding/blood/burst`:
a snappy Blood/X11 region screenshot and clip tool (Print-key scrot/maim replacement)
with a Windows-Snipping-Tool-style dashed-border drag selector.

- Expert gap: measured X11 pitfalls (libXcursor 12-19 ms, overlay map stall, SHM
  layout errors) are already folded into the plan's contracts; the worker must not
  re-derive or bypass them.
- Raw material: the committed `x11.blood`, `scripts/latency.py`, the plan's verified
  facts table, and the card's own tests.
- Methods/tools: `blood test` RED→GREEN, `blood check`, `blood build burst.main`,
  `bash scripts/e2e-<card>.sh`, `python3 scripts/latency.py`, `xdotool` for e2e.
- Outside judge: the card's done-check command and its exit status, rerun by the
  orchestrator; e2e PNG/GIF dimensions checked from file bytes, not from logs.

## Success Criteria

- Card-specific: the done-check in the plan passes exactly, with output matching
  the plan's expected result.
- Only files owned by the card are modified; forbidden files stay untouched.
- Tests were written before implementation (RED observed, then GREEN).
- Commit uses the card's Conventional Commit subject; no push.

## External Context

- Plan: `plans/burst-capture.md` (read the facts table, conventions, and your card
  in full before editing).
- Binding contract: `x11.blood` (do not edit; report needed changes instead).
- FFI guide: `blood guide ffi`, `blood guide language`, `blood guide traps`.
- Machine display: `DISPLAY=:1`, root 7808x2160, monitors at 2048,0 / 0,504 / 5888,540.
- Shared prompt for all cards; variables are per-card.

## Optimized Prompt

```text
You are implementing card {{card_id}} of the burst project in ~/coding/blood/burst.

1. Read plans/burst-capture.md. Read only these sections before starting: "Verified facts
   on this machine", "Shared conventions", and the section for card {{card_id}}. Use the
   blood skill: `blood guide language`, `blood guide ffi`, `blood guide traps`.
2. Check `git status --short`; leave pre-existing changes alone. You own only: {{owned_files}}.
   Do not edit x11.blood, package.blood, package.lock, plans/, prompts/, or scripts/latency.py.
3. Follow the card's "Steps" in order. Where the card says to write tests first, write the
   test file, run `blood test {{card_id}}` (or the card's test command) and record the RED
   output before implementing. Then implement the minimum that passes.
4. Build with `blood build burst.main -o ./burst`. Run the card's done-check command and
   paste its real output. If it fails, fix and rerun (max 3 edit-test cycles, then stop and
   report the failure honestly).
5. Commit ONLY your owned files: `git add <owned files>` then
   `git commit -m "{{commit_subject}}" -- <owned files>`. Do not push. Do not amend.

Bans: no XCreateFontCursor/XCreatePixmapCursor/libXcursor; no full-frame compose per motion;
no `git add -A`; no edits outside owned files; no claims without running the command.

Report at the end, in plain text:
- status: DONE or BLOCKED
- files changed (git show --stat HEAD)
- commands run with exit codes and the done-check's actual output
- RED evidence (the failing test output) for test-first cards
- risks and anything left undone
```

Saved: `prompts/burst-cards.md`

Card variable values (launch each with `card runner plans/burst-capture.md <card-id>`):

| Card | `card_id` | `owned_files` | `commit_subject` |
|---|---|---|---|
| 1 | `geom` | `geom.blood`, `geom_tests.blood` | `feat: add capture geometry and dirty-tile planner` |
| 2 | `frame` | `frame.blood`, `frame_tests.blood` | `feat: composite dim, dashed border, crosshair, and RGBA crop` |
| 3 | `shot` | `overlay.blood`, `shot.blood`, `output.blood`, `main.blood`, `scripts/e2e-shot.sh`, `README.md` | `feat: add burst shot region capture with overlay and clipboard` |
| 4 | `clip` | `clip.blood`, `main.blood`, `scripts/e2e-clip.sh`, `README.md` | `feat: add burst clip rectangle recording to WebM and GIF` |
| 5 | `wire-i3` | `scripts/install.sh`, `README.md`, `the i3 config template` | `feat: install burst binary and wire Print key` |

## Adapter Notes

- Model: 1214 worker `opendesign/deepseek-v4.1-flash-eco` via `card runner` (user invoked
  `card runner`; default card order, sequential in main checkout).
- one shared template, five variable rows.

## Eval Set

Prepared (not executed here): grader reruns each card's done-check in a fresh shell and
rejects out-of-scope files. Executed during planning: x11 binding compiled and ran
(open/grab/grab_to_cursor 0.9–1.3 ms), e2e latency baseline for maim (21–45 ms), ffmpeg
WebM/GIF command exit 0.

## Optimization Log

- Depth tweaks kept: contract-level pixel formulas (dim 140/256, dash 6-on/4-off, border
  inside selection, crosshair rule); exact SHM struct layouts; explicit measure-then-tile
  rule; tests-first per pure card; e2e via xdotool with dimension assertions.
- Skipped: per-card bespoke prompts (one template), benchmark competition harness.
- Rejected scope growth: Wayland, annotation editor, uploader, scrolling capture.

## Residual Risks

- X11 overlay behavior depends on picom; if picom is disabled the 24-bit overlay still
  draws, but first-frame timing may differ.
- `card runner` workers cannot push; dotfiles repo card must commit/push in its own repo.
- e2e scripts use fixed screen coordinates valid for this monitor layout.
