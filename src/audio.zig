//! SDL output for live tracker music and the original fixed-point sample mixer.

const std = @import("std");
const c = @import("c");
const data = @import("data");
const sim = @import("game.zig");
const tracker = @import("judas_compat.zig");

const spec: c.SDL_AudioSpec = .{ .format = c.SDL_AUDIO_S16, .channels = 2, .freq = 22050 };

pub const Audio = struct {
    stream: ?*c.SDL_AudioStream = null,
    track: usize = 0,
    muted: bool = false,

    pub fn init() !Audio {
        var self: Audio = .{};
        errdefer self.deinit();
        self.stream = c.SDL_OpenAudioDeviceStream(
            c.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,
            &spec,
            null,
            null,
        ) orelse return error.AudioDevice;
        try tracker.load(data.music[0]);
        if (!c.SDL_ResumeAudioStreamDevice(self.stream)) return error.AudioDevice;

        return self;
    }

    pub fn deinit(self: *Audio) void {
        if (self.stream) |stream| c.SDL_DestroyAudioStream(stream);
        tracker.deinit();
        self.* = .{};
    }

    pub fn update(self: *Audio, game: *sim.Game) void {
        defer game.sound_count = 0;
        const stream = self.stream orelse return;
        const track: usize = if (game.phase == .playing or game.phase == .paused or game.phase == .results)
            game.music_track
        else
            0;

        if (track != self.track) {
            tracker.load(data.music[track]) catch return;
            self.track = track;
        }

        for (game.sounds[0..game.sound_count]) |sound| {
            const pan: i32 = @intFromFloat(@as(f64, @floatFromInt(sound.x)) / 2.55);
            tracker.effect(
                data.sounds[sound.id],
                @intCast(@max(1, 22050 + sound.pitch)),
                sound.volume,
                @intCast(@mod(pan, 256)),
            );
        }

        var buffer: [1024]i16 = undefined;

        while (c.SDL_GetAudioStreamQueued(stream) < 8192) {
            tracker.mix(&buffer, game.music);
            if (self.muted) @memset(&buffer, 0);
            if (!c.SDL_PutAudioStreamData(stream, &buffer, @sizeOf(@TypeOf(buffer)))) break;
        }
    }
};
