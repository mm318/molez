// Embedded game resources.

pub const main_dat = @embedFile("MAIN.DAT");
pub const main_idx = @embedFile("MAIN.IDX");
pub const weapons = @embedFile("WEAPONS.CFG");
pub const angles = @embedFile("ANGLES.BIN");
pub const rays = @embedFile("RAYS.BIN");
pub const scenes = [_][]const u8{
    @embedFile("LUNAR.SCN"),
    @embedFile("SWAMP.SCN"),
    @embedFile("WASTELND.SCN"),
    @embedFile("INFERNO2.SCN"),
    @embedFile("ROCK.SCN"),
    @embedFile("BELTO.SCN"),
    @embedFile("WW2.SCN"),
};

pub const sounds = [_][]const u8{
    @embedFile("EXP10.SFX"),
    @embedFile("EXP20.SFX"),
    @embedFile("EXP21.SFX"),
    @embedFile("EXP21.SFX"),
    @embedFile("EXP30.SFX"),
    @embedFile("SHOTGUN.SFX"),
    @embedFile("SHOT.SFX"),
    @embedFile("PULL.SFX"),
    @embedFile("ROCKET.SFX"),
    @embedFile("THROW.SFX"),
    @embedFile("ALIVE.SFX"),
    @embedFile("DEATH1.SFX"),
    @embedFile("DEATH2.SFX"),
    @embedFile("DEATH3.SFX"),
    @embedFile("BUMP.SFX"),
    @embedFile("SELECT.SFX"),
    @embedFile("MOVEUP.SFX"),
    @embedFile("MOVEDOWN.SFX"),
    @embedFile("HURT1.SFX"),
    @embedFile("HURT2.SFX"),
    @embedFile("HURT3.SFX"),
    @embedFile("DROPSHEL.SFX"),
    @embedFile("RELOADED.SFX"),
    @embedFile("LARPA.SFX"),
    @embedFile("BLASTER.SFX"),
    @embedFile("RIFLE.SFX"),
    @embedFile("BEGIN.SFX"),
    @embedFile("INTRO.SFX"),
    @embedFile("PICKUP.SFX"),
    @embedFile("MISS_ACT.SFX"),
    @embedFile("LAUNCHER.SFX"),
    @embedFile("SSHOTGUN.SFX"),
    @embedFile("DIGGER.SFX"),
    @embedFile("GRENBUMP.SFX"),
    @embedFile("FLAMER.SFX"),
    @embedFile("PLASMA.SFX"),
};

pub const music = [_][]const u8{
    @embedFile("MENU.MUS"),
    @embedFile("INGAME1.MUS"),
    @embedFile("INGAME2.MUS"),
};
