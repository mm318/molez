# JUDAS 2.10d S3M player

Minimal subset of [JUDAS](https://github.com/volkertb/JUDAS).

Original authors: Cadaver (Lasse Öörni), Yehar (Olli Niemitalo), and Black Spider.

The upstream license and licensing notes are preserved in [LICENSE.md](LICENSE.md).

Only the S3M sequencer, shared tables, and their headers are included. DOS device
drivers, assembly, other module formats, sample loaders, demos, and sample assets
are omitted. Local portability changes add header guards, replace `<mem.h>` with
`<stdint.h>`, and use pointer-sized casts for the obsolete DOS code-lock range.
Unsigned plain characters preserve the original Watcom behavior.

This Zig package exports the `judas` module (generated C bindings linked to the
static `judas` library) and the `judas` library artifact. Consumers provide the
channel array, device/error globals, tempo/player globals, memory I/O, sample
allocation, and memory-lock callbacks used by the sequencer. Molez implements
these and its software mixer in `src/judas_compat.zig`.

The optional `system_include_path` and `lto` build options support Emscripten.
