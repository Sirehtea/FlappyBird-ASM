# Flappy Bird — Computersystemen (VUB)

An interactive graphical flying-bird game in Intel 80386 32-bit assembly.
Environment: ASMBox (DOSBox), Turbo Assembler IDEAL syntax, Watcom WMake/WLINK and PMODEW.

## Build and run

Extract the ZIP into its own folder (for example, `c_disk\FBIRD`). Run the commands below from that folder in ASMBox. Keep these five required files together:

- `FBIRD.ASM`
- `MAKEFILE`
- `BIRD.BIN`
- `BG.BIN`
- `BG.PAL`

In ASMBox:

```dos
wmake
FBIRD.exe
```

The generated EXE and OBJ are not included. No Python installation is needed for the DOS build.

## Controls

- Main menu: 1 (Easy), 2 (Normal), 3 (Hard), Esc (exit). The number row works without Shift on AZERTY and QWERTY keyboards.
- Space starts a round. Press Space again to flap; each new press gives one impulse.
- During the ready screen or a round, M returns to the main menu and Esc exits. Both AZERTY and QWERTY positions of M are supported throughout the game.
- Game over: Space creates a new round, M returns to the menu, Esc exits.

## Gameplay

- The landscape scrolls and loops.
- Four reusable pipe records generate changing gap positions, distances (100–180 pixels), and three distinct gap sizes. Adjacent pipes always use different size categories.
- Each pipe is constructed from a narrow body and wider caps; collisions use the same rectangles.
- Start with three lives. After a collision, the bird is recentered and blinks during a short recovery period.
- A successfully passed pipe scores one point, only once. A hit pipe awards no point and loses its uncollected bonus, even when a shield or recovery protects the bird. Already collected effects follow their usual rules. Bonuses on other pipes remain available during recovery.
- The high score persists until the program exits. The HUD shows six digits.
- Bonuses spawn in pipe openings with a 25% chance: red = +1 life (maximum 3), blue = shield (absorbs one hit), yellow = temporary slowdown (one pixel less pipe movement per update for the next 175 updates).
- Difficulty changes pipe velocity and gap size. At score zero, the small/medium/large gaps are 56/74/92 (Easy), 48/66/84 (Normal), and 40/58/76 (Hard). Each difficulty narrows gaps by up to 8 pixels as the score rises, with a minimum of 36 pixels.

## Implementation

- `STRUC pipe_record`: reusable contiguous obstacle data, accessed using `SIZE pipe_record`.
- Xorshift32 PRNG initialized from the BIOS clock.
- Mode 13h: 320 x 200, indexed 8-bit pixels.
- Draw the entire frame into a 64,000-byte RAM buffer, then copy to VGA with `REP MOVSD`. Horizontal fills use `REP STOSB`.
- The background is 640 x 200 bytes. Each row is copied with wrap-around; `BG.PAL` defines 16 landscape colors, leaving the original bird palette intact.
- Keyboard IRQ1: use DPMI protected-mode vector services and scan codes during gameplay; restore the original vector before static menus and exit. BIOS keyboard handles the main and game-over menus.
- PC speaker sound effects via the PIT.

## Optional asset conversion (on the host)

`BG.PNG` is the landscape preview/source. `ASSETS.PY` generates an original seamless landscape or converts a supplied 640 x 200 image to the reserved VGA palette.

```sh
python -m pip install Pillow
python ASSETS.PY
# or convert your own 640 x 200 image:
python ASSETS.PY my_background.png
```

The script generates `BG.BIN` (128,000 bytes), `BG.PAL` (48 bytes), and `BG.PNG`.
The original `BIRD.BIN` is a 12 x 10 sprite (120 bytes); palette index 0 is transparent.

## ASMBox verification checklist

- Build with a clean `wmake` and start the executable.
- Select each difficulty and start with Space.
- Try the number row without Shift, single presses and held Space, both M positions, Esc and restart.
- Observe the background seam and pipes entering/leaving both screen edges.
- Check that repeated collision frames do not immediately remove all lives.
- Hit the edge of a pipe with a bonus before collecting it. The icon should disappear, recentering should give no bonus, and the score should stay the same for that pipe.
- Collect a bonus before hitting a pipe. A shield absorbs one hit. An active slowdown continues. Check that the next pipe can still give a bonus.
- Collect each bonus and check the HUD and sound effects.
- Check score/highscore, game over, and that keyboard and text mode work again after exit.
