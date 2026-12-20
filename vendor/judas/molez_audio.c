/* Portable memory I/O and software mixing for the original JUDAS S3M player.
 * Original player and tables: Cadaver and Yehar, JUDAS 2.06y (see LICENSE.txt).
 */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "judas.h"
#include "molez_audio.h"

CHANNEL judas_channel[CHANNELS];
unsigned judas_device = DEV_FILE;
int judas_error;
unsigned char judas_bpmtempo = 125;
unsigned judas_bpmcount;
void (*judas_player)(void);
static const uint8_t *input;
static size_t input_length, input_position;
static unsigned next_effect;
static SAMPLE effects[CHANNELS];

int judas_open(char *name) { (void)name; input_position = 0; return 1; }
void judas_close(int handle) { (void)handle; }
int judas_read(int handle, void *buffer, int size) {
    (void)handle;
    if (size < 0 || (size_t)size > input_length - input_position) return 0;
    memcpy(buffer, input + input_position, (size_t)size);
    input_position += (size_t)size;
    return size;
}
int judas_seek(int handle, int offset, int whence) {
    (void)handle;
    int64_t position = offset;
    if (whence == SEEK_CUR) position += (int64_t)input_position;
    else if (whence == SEEK_END) position += (int64_t)input_length;
    if (position < 0 || (uint64_t)position > input_length) return -1;
    input_position = (size_t)position;
    return (int)position;
}
int judas_memlock(void *address, unsigned size) { (void)address; (void)size; return 1; }
int judas_memunlock(void *address, unsigned size) { (void)address; (void)size; return 1; }
void *locked_malloc(int size) { return calloc(1, size); }
void locked_free(void *address) { free(address); }
SAMPLE *judas_allocsample(int length) {
    if (length <= 0) return NULL;
    SAMPLE *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    char *allocation = calloc(1, (size_t)length + 260);
    if (!allocation) { free(s); return NULL; }
    s->start = allocation + 4;
    s->end = s->start + length;
    s->repeat = s->start;
    return s;
}
void judas_freesample(SAMPLE *s) {
    if (s) { free(s->start - 4); free(s); }
}
void judas_ipcorrect(SAMPLE *s) {
    if (!s || s->end <= s->start) return;
    size_t length = (size_t)(s->end - s->start);
    size_t unit = (s->voicemode & VM_16BIT) ? 2 : 1;
    for (size_t i = 0; i < 256; ++i) {
        if ((s->voicemode & VM_LOOP) && s->end > s->repeat)
            s->end[i] = s->repeat[i % (size_t)(s->end - s->repeat)];
        else s->end[i] = s->start[length - unit + i % unit];
    }
}

/* Inclusion keeps the original player's internal state available to the
 * bounded regression interface below without changing its sequencing code. */
#include "judass3m.c"

int molez_music_load(const uint8_t *bytes, size_t length) {
    molez_music_free();
    input = bytes; input_length = length;
    if (length < 96 || memcmp(bytes + 44, "SCRM", 4)) return 0;
    if (bytes[32] + ((unsigned)bytes[33] << 8) > S3M_MAXORDER ||
        bytes[34] + ((unsigned)bytes[35] << 8) > S3M_MAXINSTRUMENTS ||
        bytes[36] + ((unsigned)bytes[37] << 8) > S3M_MAXPATTERNS) return 0;
    for (unsigned i = 0; i < CHANNELS; ++i) judas_channel[i].mastervol = 64;
    if (!judas_loads3m("embedded")) return 0;
    for (unsigned i = 0; i < CHANNELS; ++i) judas_channel[i].mastervol = i < (unsigned char)s3m_channels ? 20 : 40;
    judas_plays3m(0);
    next_effect = judas_gets3mchannels();
    return 1;
}
void molez_music_free(void) {
    judas_frees3m();
    memset(judas_channel, 0, sizeof judas_channel);
    judas_player = NULL;
    judas_bpmcount = 0;
}
void molez_music_tick(void) { if (judas_player) judas_player(); }
void molez_music_state(uint32_t *out) {
    *out++ = s3m_pos; *out++ = s3m_line; *out++ = s3m_tickcount; *out++ = judas_bpmtempo;
    for (unsigned i = 0; i < 32; ++i) {
        CHANNEL *c = &judas_channel[i];
        *out++ = c->freq; *out++ = (uint16_t)c->vol; *out++ = c->panning; *out++ = c->voicemode;
    }
}
void molez_audio_effect(const int8_t *samples, size_t length, unsigned frequency, unsigned volume, unsigned pan) {
    unsigned first = (unsigned char)s3m_channels;
    if (first >= CHANNELS || !length) return;
    if (++next_effect >= CHANNELS) next_effect = first;
    SAMPLE *s = &effects[next_effect];
    memset(s, 0, sizeof *s);
    s->start = (char *)samples; s->repeat = s->start; s->end = s->start + length;
    CHANNEL *c = &judas_channel[next_effect];
    c->pos = s->start; c->repeat = s->repeat; c->end = s->end; c->smp = s;
    c->freq = frequency; c->fractpos = 0; c->vol = (int16_t)(volume << 8);
    c->panning = (uint8_t)pan; c->voicemode = VM_ON;
}
void molez_audio_mix(int16_t *output, size_t frames, int music_enabled) {
    size_t segment_left = 0;
    unsigned end_check = 0;
    for (size_t frame = 0; frame < frames; ++frame) {
        if (judas_player && !judas_bpmcount) {
            judas_player();
            judas_bpmcount = (22050u * 5u / 2u) / (judas_bpmtempo ? judas_bpmtempo : 125u);
        }
        if (!segment_left) {
            segment_left = frames - frame;
            if (judas_player && segment_left > judas_bpmcount) segment_left = judas_bpmcount;
            end_check = (unsigned)(segment_left & 15u);
            if (!end_check) end_check = 16;
        }
        int32_t left = 0, right = 0;
        for (unsigned i = 0; i < CHANNELS; ++i) {
            CHANNEL *c = &judas_channel[i];
            if (!(c->voicemode & VM_ON) || !c->smp || !c->pos || !c->freq) continue;
            unsigned unit = (c->voicemode & VM_16BIT) ? 2u : 1u;
            const char *position = c->pos;
            if (position >= c->end) {
                if ((c->voicemode & VM_LOOP) && c->end > c->repeat)
                    position = c->repeat + (position - c->end) % (c->end - c->repeat);
                else position = c->end - unit;
            }
            int32_t value = unit == 2 ? ((int16_t)(uint16_t)((uint8_t)position[0] | ((uint16_t)(uint8_t)position[1] << 8))) : (int8_t)*position;
            unsigned volume = (((unsigned)(uint16_t)c->vol > 16384u ? 16384u : (unsigned)(uint16_t)c->vol) * c->mastervol) >> 14;
            unsigned vl, vr;
            if (c->panning == 0) { vl = volume * 2; vr = 0; }
            else if (c->panning == 128) { vl = vr = volume; }
            else if (c->panning == 255) { vl = 0; vr = volume * 2; }
            else { vl = volume * (256u - c->panning) >> 7; vr = volume * c->panning >> 7; }
            if (vl > 255) vl = 255;
            if (vr > 255) vr = 255;
            if (music_enabled || i >= (unsigned char)s3m_channels) {
                left += (value * (int32_t)vl) >> (unit == 2 ? 10 : 2);
                right += (value * (int32_t)vr) >> (unit == 2 ? 10 : 2);
            }
            uint32_t phase = c->fractpos + (uint32_t)(((uint64_t)c->freq << 16) / 22050u);
            c->fractpos = (uint16_t)phase;
            c->pos += (phase >> 16) * unit;
            if (end_check == 1 && c->pos >= c->end) {
                if ((c->voicemode & VM_LOOP) && c->end > c->repeat)
                    c->pos = c->repeat + (c->pos - c->end) % (c->end - c->repeat);
                else c->voicemode = VM_OFF;
            }
        }
        /* The original fast mixer accumulates signed 16-bit significant data. */
        left = (int16_t)left * 4; right = (int16_t)right * 4;
        output[frame * 2] = (int16_t)(left < -32768 ? -32768 : left > 32767 ? 32767 : left);
        output[frame * 2 + 1] = (int16_t)(right < -32768 ? -32768 : right > 32767 ? 32767 : right);
        if (judas_bpmcount) --judas_bpmcount;
        --segment_left;
        if (!--end_check) end_check = 16;
    }
}
