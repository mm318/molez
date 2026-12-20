//! Live S3M sequencing and fixed-point PCM mixing through the portable JUDAS player.
extern fn molez_music_load([*]const u8, usize) c_int;
extern fn molez_music_free() void;
extern fn molez_audio_mix([*]i16, usize, c_int) void;
extern fn molez_audio_effect([*]const i8, usize, c_uint, c_uint, c_uint) void;
extern fn molez_music_tick() void;
extern fn molez_music_state([*]u32) void;

pub fn load(bytes: []const u8) !void {
    if (molez_music_load(bytes.ptr, bytes.len) == 0) return error.InvalidModule;
}
pub fn deinit() void {
    molez_music_free();
}
pub fn mix(samples: []i16, music: bool) void {
    molez_audio_mix(samples.ptr, samples.len / 2, @intFromBool(music));
}
pub fn effect(bytes: []const u8, frequency: u32, volume: u8, pan: u8) void {
    molez_audio_effect(@ptrCast(bytes.ptr), bytes.len, frequency, volume, pan);
}
pub fn tick() void {
    molez_music_tick();
}
pub fn state() [132]u32 {
    var result: [132]u32 = undefined;
    molez_music_state(&result);
    return result;
}
