#pragma once
#ifndef MOLEZ_AUDIO_H
#define MOLEZ_AUDIO_H
#include <stddef.h>
#include <stdint.h>
int molez_music_load(const uint8_t *bytes, size_t length);
void molez_music_free(void);
void molez_audio_mix(int16_t *output, size_t frames, int music_enabled);
void molez_audio_effect(const int8_t *samples, size_t length, unsigned frequency, unsigned volume, unsigned pan);
void molez_music_tick(void);
void molez_music_state(uint32_t *output);
#endif
