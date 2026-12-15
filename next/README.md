# next/: Zyxdrasil for Linux on upstream norns

The rebuild of Zyxdrasil for Linux on **monome/norns v3.0.2, untouched**
(`third-party/norns`), plus code written for this project. It grows here, next to the
current app, and moves to the top of the repository when it replaces it.

```
patches/norns/   each change to norns, one purpose per patch, with a header saying why
src/standins/    the Pi's OLED and headphone-amp drivers, as nothing on a computer
src/window/      the window (SDL): norns' screen:sdl and input:sdl slots, the layout,
                 the NORNS and TERM looks, keys and mouse
lua/             our own Lua, added beside norns' (never in place of a norns file)
src/home_we/     /home/we for Zyxdrasil's own paths (an LD_PRELOAD library)
linux/           build.sh, and the launcher zyxdrasil.sh
tests/           run.sh
wscript          the build (waf), only what Zyxdrasil needs
```

## Build and run

Needs what `BUILDING.md` lists for the current app, plus `libsdl2-dev`; and
`git submodule update --init --recursive third-party/norns`.

```
next/linux/build.sh          # into build-new/
next/linux/zyxdrasil.sh      # the window; --terminal: norns' Lua prompt in the terminal
next/tests/run.sh [--verdandi <checkout>]
```

The home is `~/zyxdrasil` (or `ZYXDRASIL_HOME`), as for the current app; do not run both
at once on the same home.

## What it does

- **Only Zyxdrasil runs** (patch 09): `core/script.lua` refuses any other file, mods are
  off, SELECT lists Zyxdrasil alone.
- **Offline** (patches 06, 07, 10): no wifi, update or settings menus; norns' OSC ports
  8888 and 9999 on loopback only; "update" refused and nothing run through sudo.
- **The window** (src/window/window.h): the screen on the left, K1–K3, E1–E3 and the
  toggles on the right, as in the current app; NORNS or TERM (green, amber, modern, with
  or without the glow): the switch, F12, or SYSTEM > LOOK. F10 the screen alone, F11
  full screen. GRID, ARC and the audio controls are drawn but come in R3–R5.
- **The keys** (src/window/keymap.h): the keyboard goes to norns' keyboard, as a USB
  keyboard on a norns; norns' keys are on Left Alt (1 2 3, Enter, Space, Backspace,
  Q W / A S / Z X, the arrows; Shift for 5 steps); Alt + Esc: norns mode.
- **`/home/we`**: Zyxdrasil writes to `/home/we/...` as on a norns; programs started by
  the launcher see Zyxdrasil's home there. Nothing is made at `/home/we`.
- **Sound** through PipeWire's JACK.
