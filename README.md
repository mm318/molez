# Molez

A local multiplayer action game reconstructed in Zig and SDL3, with destructible
terrain and embedded game resources.

## Usage

### Installation

```bash
git clone https://github.com/mm318/molez.git
```

### Build

Run all commands from the `molez` directory. Use Zig 0.17.1.

SDL 3.4.22 is built from the shared [SDL-zig](https://github.com/mm318/SDL-zig)
package, pinned to a commit in `build.zig.zon`. The local JUDAS 2.10d package
provides S3M music playback.

#### Targeting Native Desktop

To build and run:

```bash
zig build -Doptimize=safe run
```

#### Targeting Web Browser

For the browser version, install the pinned Emscripten SDK once, then build and
serve the generated files:

```bash
zig build install-emsdk
zig build -Dtarget=wasm32-emscripten -Doptimize=safe
python3 -m http.server 8000 --directory zig-out/www
```

Open `http://localhost:8000/` and focus the game canvas to play.
Serve the whole `zig-out/www` directory on localhost or HTTPS. The included
`coi-serviceworker.js` provides cross-origin isolation and may reload the page
when first registered.

### Players

Each of the four players can be set to `OFF`, `MAN` or `CPU` in the main menu.
Player 1 starts as `MAN` and the others as `CPU`. Any combination with at least
one player works, including matches between computer players only.

Computer players use the same buttons, aiming speed and reload times as people,
and react to others with a short delay.

### Develop

To run the tests:

```bash
zig build -Doptimize=safe test
```

To format the source code:

```bash
zig fmt .
```

## Credits

Original Molez game and resources: FRACTiLE Games. Build and SDL integration
include work by Carl Åstholm. See [third-party notices](THIRD_PARTY_NOTICES.md)
for attribution and license terms.
