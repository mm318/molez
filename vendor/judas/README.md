# JUDAS S3M player

Player and tables from JUDAS 2.06y by Cadaver and Yehar, distributed with full
source and permission for use for any purpose. See `LICENSE.txt`.

Source distribution: [Hornet archive](https://www.hornet.org/music/programs/players/jdas206y.zip).
Archive SHA-256: `135ea188910da6f3f48813338cc11d5f9f3058c3bf20725ab6d50dc96276bbee`.

Portability changes add header guards, normalize pragma syntax, replace the DOS
memory header, and use a pointer-sized cast for the obsolete code-lock range.
The code is compiled with unsigned plain characters, matching Watcom's default.
`molez_audio.c` supplies memory-backed loading and portable fixed-point PCM output;
hardware drivers and DOS assembly are excluded.
