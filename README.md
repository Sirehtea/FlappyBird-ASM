# Flappy Bird — Computersystemen (VUB)

A small Flappy Bird-style prototype in **32-bit x86 assembly**, for the Computersystemen course project.

**Environment:** ASMBox (DOSBox), Turbo Assembler (TASM, IDEAL syntax), WLINK/PMODEW.

## Current functionality

- Keyboard-controlled bird with gravity and flap impulse
- Two scrolling pipes with pseudorandom gaps
- Collision detection, score and in-session high score
- Three speed settings, game-over and restart
- 80×25 text-mode display (initial project checkpoint; graphical polish is not implemented yet)

## Build and run

Copy the repository files into a folder accessible from the course **ASMBox** environment.
From that folder, run:

```dos
wmake
HELLO.exe
```

The supplied `MAKEFILE` invokes TASM and WLINK. `HELLO.exe` and `HELLO.obj` are generated locally and are deliberately not tracked in Git.

## Controls

- Menu: `1`, `2`, `3` to choose difficulty; `Esc` to quit
- Gameplay: `Space` to flap; `Esc` to quit
- Game over: `Space` to restart; `M` for menu; `Esc` to quit

## Key source files

- `HELLO.ASM`: program logic and data
- `MAKEFILE`: assembly and linking commands
- `.gitignore`: excludes generated files and editor artifacts
