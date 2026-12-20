//! Memory-backed JUDAS S3M playback and Molez's fixed-point stereo mixer.
//! Sequencer and tables: Cadaver and Yehar, JUDAS 2.10d (deps/judas/LICENSE.md).

const std = @import("std");
const judas = @import("judas");

const sample_rate = 22050;
const channel_count = judas.CHANNELS;
const zero_channel: judas.CHANNEL = std.mem.zeroes(judas.CHANNEL);
const zero_sample: judas.SAMPLE = std.mem.zeroes(judas.SAMPLE);

// The original sequencer calls these host services and updates this mixer state.
export var judas_channel: [channel_count]judas.CHANNEL = @splat(zero_channel);
export var judas_device: c_uint = judas.DEV_FILE;
export var judas_error: c_int = 0;
export var judas_bpmtempo: u8 = 125;
export var judas_bpmcount: c_uint = 0;
export var judas_player: ?*const fn () callconv(.c) void = null;

var input: []const u8 = &.{};
var input_position: usize = 0;
var next_effect: usize = 0;
var effects: [channel_count]judas.SAMPLE = @splat(zero_sample);

extern "c" fn calloc(usize, usize) ?*anyopaque;
extern "c" fn free(?*anyopaque) void;

export fn judas_open(_: [*c]const u8) c_int {
    input_position = 0;

    return 1;
}

export fn judas_close(_: c_int) void {}

export fn judas_read(_: c_int, buffer: ?*anyopaque, size: c_int) c_int {
    if (size <= 0) return 0;

    const length: usize = @intCast(size);
    if (length > input.len - input_position) return 0;

    const destination: [*]u8 = @ptrCast(buffer orelse return 0);
    @memcpy(destination[0..length], input[input_position..][0..length]);
    input_position += length;

    return size;
}

export fn judas_seek(_: c_int, offset: c_int, whence: c_int) c_int {
    var position: i64 = offset;

    switch (whence) {
        judas.SEEK_SET => {},
        judas.SEEK_CUR => position += @intCast(input_position),
        judas.SEEK_END => position += @intCast(input.len),
        else => return -1,
    }

    if (position < 0 or position > input.len or position > std.math.maxInt(c_int)) return -1;

    input_position = @intCast(position);

    return @intCast(position);
}

export fn judas_memlock(_: ?*anyopaque, _: c_uint) c_int {
    return 1;
}

export fn judas_memunlock(_: ?*anyopaque, _: c_uint) c_int {
    return 1;
}

export fn locked_malloc(size: c_int) ?*anyopaque {
    if (size <= 0) return null;

    return calloc(1, @intCast(size));
}

export fn locked_free(address: ?*anyopaque) void {
    free(address);
}

export fn judas_allocsample(length: c_int) ?*judas.SAMPLE {
    if (length <= 0) return null;

    const sample: *judas.SAMPLE = @ptrCast(@alignCast(calloc(1, @sizeOf(judas.SAMPLE)) orelse return null));
    const allocation: [*]u8 = @ptrCast(calloc(1, @as(usize, @intCast(length)) + 260) orelse {
        free(sample);

        return null;
    });
    sample.start = allocation + 4;
    sample.end = sample.start + @as(usize, @intCast(length));
    sample.repeat = sample.start;

    return sample;
}

export fn judas_freesample(sample: ?*judas.SAMPLE) void {
    if (sample) |s| {
        free(s.start - 4);
        free(s);
    }
}

export fn judas_ipcorrect(sample: ?*judas.SAMPLE) void {
    const s = sample orelse return;
    if (@intFromPtr(s.end) <= @intFromPtr(s.start)) return;

    const length = @intFromPtr(s.end) - @intFromPtr(s.start);
    const unit: usize = if (s.voicemode & judas.VM_16BIT != 0) 2 else 1;

    for (0..256) |i| {
        s.end[i] = if (s.voicemode & judas.VM_LOOP != 0 and @intFromPtr(s.end) > @intFromPtr(s.repeat))
            s.repeat[i % (@intFromPtr(s.end) - @intFromPtr(s.repeat))]
        else
            s.start[length - unit + i % unit];
    }
}

pub fn load(bytes: []const u8) !void {
    deinit();
    if (bytes.len < 96 or !std.mem.eql(u8, bytes[44..48], "SCRM")) return error.InvalidModule;

    if (std.mem.readInt(u16, bytes[32..34], .little) > 256 or
        std.mem.readInt(u16, bytes[34..36], .little) > 100 or
        std.mem.readInt(u16, bytes[36..38], .little) > 100) return error.InvalidModule;

    input = bytes;
    defer input = &.{};

    for (&judas_channel) |*channel| channel.mastervol = 64;

    if (judas.judas_loads3m(@constCast("embedded")) == 0) {
        deinit();

        return error.InvalidModule;
    }

    const music_channels = judas.judas_gets3mchannels();

    for (&judas_channel, 0..) |*channel, i| channel.mastervol = if (i < music_channels) 20 else 40;
    judas.judas_plays3m(0);
    next_effect = music_channels;
}

pub fn deinit() void {
    judas.judas_frees3m();
    @memset(&judas_channel, zero_channel);
    judas_player = null;
    judas_bpmcount = 0;
}

pub fn tick() void {
    if (judas_player) |player| player();
}

pub fn state() [132]u32 {
    var result: [132]u32 = undefined;
    result[0..4].* = .{ judas.judas_gets3mpos(), judas.judas_gets3mline(), judas.judas_gets3mtick(), judas_bpmtempo };

    for (&judas_channel, 0..) |*channel, i| {
        result[4 + i * 4 ..][0..4].* = .{
            channel.freq,
            @as(u16, @bitCast(channel.vol)),
            channel.panning,
            channel.voicemode,
        };
    }

    return result;
}

pub fn effect(bytes: []const u8, frequency: u32, volume: u8, pan: u8) void {
    const first = judas.judas_gets3mchannels();
    if (first >= channel_count or bytes.len == 0) return;

    next_effect += 1;
    if (next_effect >= channel_count) next_effect = first;
    const sample = &effects[next_effect];
    sample.* = zero_sample;
    sample.start = @constCast(bytes.ptr);
    sample.repeat = sample.start;
    sample.end = sample.start + bytes.len;
    const channel = &judas_channel[next_effect];
    channel.pos = sample.start;
    channel.repeat = sample.repeat;
    channel.end = sample.end;
    channel.smp = sample;
    channel.freq = frequency;
    channel.fractpos = 0;
    channel.vol = @bitCast(@as(u16, volume) << 8);
    channel.panning = pan;
    channel.voicemode = judas.VM_ON;
}

pub fn mix(output: []i16, music_enabled: bool) void {
    const frames = output.len / 2;
    const music_channels = judas.judas_gets3mchannels();
    var segment_left: usize = 0;
    var end_check: usize = 0;

    for (0..frames) |frame| {
        if (judas_player != null and judas_bpmcount == 0) {
            judas_player.?();
            judas_bpmcount = (sample_rate * 5 / 2) / @as(u32, if (judas_bpmtempo != 0) judas_bpmtempo else 125);
        }

        if (segment_left == 0) {
            segment_left = frames - frame;
            if (judas_player != null) segment_left = @min(segment_left, judas_bpmcount);
            end_check = segment_left & 15;
            if (end_check == 0) end_check = 16;
        }

        var left: i32 = 0;
        var right: i32 = 0;

        for (&judas_channel, 0..) |*channel, i| {
            if (channel.voicemode & judas.VM_ON == 0 or
                channel.smp == null or channel.pos == null or channel.freq == 0) continue;

            const unit: usize = if (channel.voicemode & judas.VM_16BIT != 0) 2 else 1;
            var position = channel.pos;

            if (@intFromPtr(position) >= @intFromPtr(channel.end)) {
                position = if (channel.voicemode & judas.VM_LOOP != 0 and
                    @intFromPtr(channel.end) > @intFromPtr(channel.repeat))
                    channel.repeat + (@intFromPtr(position) - @intFromPtr(channel.end)) %
                        (@intFromPtr(channel.end) - @intFromPtr(channel.repeat))
                else
                    channel.end - unit;
            }

            const value: i32 = if (unit == 2)
                @as(i16, @bitCast(@as(u16, position[0]) | (@as(u16, position[1]) << 8)))
            else
                @as(i8, @bitCast(position[0]));
            const volume = (@as(u32, @min(@as(u16, @bitCast(channel.vol)), 16384)) * channel.mastervol) >> 14;
            var vl: u32 = undefined;
            var vr: u32 = undefined;

            switch (channel.panning) {
                0 => {
                    vl = volume * 2;
                    vr = 0;
                },
                128 => {
                    vl = volume;
                    vr = volume;
                },
                255 => {
                    vl = 0;
                    vr = volume * 2;
                },
                else => {
                    vl = (volume * (256 - @as(u32, channel.panning))) >> 7;
                    vr = (volume * channel.panning) >> 7;
                },
            }

            vl = @min(vl, 255);
            vr = @min(vr, 255);

            if (music_enabled or i >= music_channels) {
                const shift: u5 = if (unit == 2) 10 else 2;
                left += (value * @as(i32, @intCast(vl))) >> shift;
                right += (value * @as(i32, @intCast(vr))) >> shift;
            }

            const phase = channel.fractpos +% @as(u32, @truncate((@as(u64, channel.freq) << 16) / sample_rate));
            channel.fractpos = @truncate(phase);
            channel.pos += (phase >> 16) * unit;

            if (end_check == 1 and @intFromPtr(channel.pos) >= @intFromPtr(channel.end)) {
                if (channel.voicemode & judas.VM_LOOP != 0 and @intFromPtr(channel.end) > @intFromPtr(channel.repeat)) {
                    channel.pos = channel.repeat + (@intFromPtr(channel.pos) - @intFromPtr(channel.end)) %
                        (@intFromPtr(channel.end) - @intFromPtr(channel.repeat));
                } else channel.voicemode = judas.VM_OFF;
            }
        }

        // The original fast mixer accumulates signed 16-bit significant data.
        left = @as(i32, @as(i16, @truncate(left))) * 4;
        right = @as(i32, @as(i16, @truncate(right))) * 4;
        output[frame * 2] = @intCast(std.math.clamp(left, -32768, 32767));
        output[frame * 2 + 1] = @intCast(std.math.clamp(right, -32768, 32767));
        if (judas_bpmcount != 0) judas_bpmcount -= 1;
        segment_left -= 1;
        end_check -= 1;
        if (end_check == 0) end_check = 16;
    }
}
