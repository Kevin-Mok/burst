# burst

Fast X11 region capture for Linux: drag a rectangle with a clear dashed
border to take a screenshot or record an animated clip.

## Build

Needs Blood `0.0.23`, `libX11`, `libXext`, `libXinerama`, `libXfixes`.

```sh
blood pkg lock
blood build burst.main -o ./burst
./burst shot
```

`x11.blood` holds the C bindings (field layouts verified against
`/usr/include/X11`). `scripts/latency.py` measures exec-to-grab latency.

