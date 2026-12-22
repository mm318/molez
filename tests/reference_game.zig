//! Keep DOS fixture checks on the settings used when the references were recorded.

const molez = @import("molez");

pub fn init(assets: *const molez.assets.Assets) molez.game.Game {
    var game = molez.game.Game.init(assets);
    game.reload_speed = .normal;
    game.lives = 12;
    game.modes = .{ .man, .man, .off, .off };
    return game;
}
