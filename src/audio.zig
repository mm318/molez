//! SDL decodes the embedded ADPCM music once; this mixer combines it with the
//! original signed 8-bit, 22050 Hz effects. SDL handles device conversion.
const std = @import("std");
const c = @import("c");
const data = @import("data");
const sim = @import("game.zig");
const rate = 22050;
const spec: c.SDL_AudioSpec = .{ .format = c.SDL_AUDIO_F32, .channels = 2, .freq = rate };
const Voice = struct { active: bool = false, id: usize = 0, cursor: usize = 0, left: f32 = 0, right: f32 = 0 };
const Track = struct { bytes: ?[*]u8 = null, samples: []const f32 = &.{} };

pub const Audio = struct {
    stream: ?*c.SDL_AudioStream = null,
    tracks: [3]Track = @splat(.{}),
    voices: [24]Voice = @splat(.{}),
    next_voice: usize = 0,
    track: usize = 0,
    cursor: usize = 0,
    muted: bool = false,

    pub fn init() !Audio {
        var self: Audio = .{};
        errdefer self.deinit();
        self.stream = c.SDL_OpenAudioDeviceStream(c.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, null, null) orelse return error.AudioDevice;
        for (&self.tracks, data.music) |*track, wav| {
            const io = c.SDL_IOFromConstMem(wav.ptr, wav.len) orelse return error.AudioFile;
            var original: c.SDL_AudioSpec = undefined;
            var bytes: [*c]u8 = null;
            var len: u32 = 0;
            if (!c.SDL_LoadWAV_IO(io, true, &original, &bytes, &len)) return error.AudioDecode;
            defer c.SDL_free(bytes);
            var converted: [*c]u8 = null;
            var converted_len: c_int = 0;
            if (!c.SDL_ConvertAudioSamples(&original, bytes, @intCast(len), &spec, &converted, &converted_len)) return error.AudioConvert;
            track.bytes = converted;
            const floats: [*]const f32 = @ptrCast(@alignCast(converted));
            track.samples = floats[0 .. @as(usize, @intCast(converted_len)) / @sizeOf(f32)];
        }
        if (!c.SDL_ResumeAudioStreamDevice(self.stream)) return error.AudioDevice;
        return self;
    }
    pub fn deinit(self: *Audio) void {
        if (self.stream) |s| c.SDL_DestroyAudioStream(s);
        for (self.tracks) |track| if (track.bytes) |bytes| c.SDL_free(bytes);
        self.* = .{};
    }
    pub fn update(self: *Audio, game: *sim.Game) void {
        defer game.sound_count = 0;
        const stream = self.stream orelse return;
        const track: usize = if (game.phase == .playing or game.phase == .paused or game.phase == .results) 1 + game.scene_index % 2 else 0;
        if (track != self.track) {
            self.track = track;
            self.cursor = 0;
        }
        for (game.sounds[0..game.sound_count]) |sound| {
            const pan = std.math.clamp(@as(f32, @floatFromInt(sound.x)) / 640, 0, 1);
            self.voices[self.next_voice] = .{ .active = true, .id = sound.id, .left = sound.volume * (1 - pan * 0.6), .right = sound.volume * (0.4 + pan * 0.6) };
            self.next_voice = (self.next_voice + 1) % self.voices.len;
        }
        var buffer: [1024]f32 = undefined;
        // At most ~93 ms queued, so inputs remain audible promptly.
        while (c.SDL_GetAudioStreamQueued(stream) < 8192) {
            @memset(&buffer, 0);
            const music = self.tracks[self.track].samples;
            for (0..512) |frame| {
                if (music.len >= 2) {
                    if (game.music) {
                        buffer[frame * 2] = music[self.cursor] * 0.35;
                        buffer[frame * 2 + 1] = music[self.cursor + 1] * 0.35;
                    }
                    self.cursor = (self.cursor + 2) % music.len;
                }
                for (&self.voices) |*voice| {
                    if (!voice.active) continue;
                    const sample = data.sounds[voice.id];
                    if (voice.cursor >= sample.len) {
                        voice.active = false;
                        continue;
                    }
                    const value = @as(f32, @floatFromInt(@as(i8, @bitCast(sample[voice.cursor])))) / 128;
                    buffer[frame * 2] += value * voice.left;
                    buffer[frame * 2 + 1] += value * voice.right;
                    voice.cursor += 1;
                }
            }
            for (&buffer) |*value| value.* = if (self.muted) 0 else std.math.clamp(value.*, -1, 1);
            if (!c.SDL_PutAudioStreamData(stream, &buffer, @sizeOf(@TypeOf(buffer)))) break;
        }
    }
};
