# Embedded resources

`MAIN.DAT`, `MAIN.IDX`, `WEAPONS.CFG` and the `.SFX` files are byte copies of the
supplied distribution. Three `.SCN` files came directly from [original/](../../original/); four
more came from `MSCENES1.ZIP` with filenames normalized to uppercase.

`MENU.WAV`, `INGAME1.WAV` and `INGAME2.WAV` are 22050 Hz stereo IMA ADPCM renders
of the corresponding original S3M `.MUS` files, produced with ffmpeg/libopenmpt.
SDL decodes them at runtime. They are not original distribution files.

`data.zig` embeds the resources. `manifest.json` records prepared asset sizes and
SHA-256 hashes. Regenerate with `python3 tools/prepare_port_assets.py`; add
`--music` to render the music again. That preparation requires ffmpeg with
libopenmpt support. Normal builds use the prepared resources directly.

Game resources retain the original FRACTiLE credits; see [original/](../../original/) and
[credits](../doc/CREDITS.md).
