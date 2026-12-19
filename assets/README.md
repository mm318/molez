# Game resources

This directory contains all resources used by the game. `data.zig` embeds them
in native and browser builds; no extraction step is needed to build or play.

- `MAIN.DAT` and `MAIN.IDX`: compressed artwork, sprites, palettes and fonts.
- `WEAPONS.CFG`: magazine sizes, clip counts, reload times and firing delays.
- `ANGLES.BIN`: 360 pairs of signed 16-bit direction samples, scaled by 1024.
- `RAYS.BIN`: 360 pairs of signed 16-bit lighting ray samples, scaled by 128.
- `.SCN` files: seven sets of background, soil and obstacle artwork.
- `.SFX` files: signed 8-bit sound effects at 22050 Hz.
- `.WAV` files: stereo IMA ADPCM music at 22050 Hz, decoded by SDL.

`manifest.json` records resource sizes and SHA-256 hashes. Original game artwork,
scenes, effects and music are credited to FRACTiLE Games and its contributors.
