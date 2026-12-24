// GameSettings.swift -- what the player can set outside the game's own menus.

import Foundation

struct GameSettings: Codable, Equatable {
    /// Mouse counts per point a finger moves while looking around. The game's
    /// own mouse sensitivity (Options > Controls > Mouse) multiplies it.
    var lookSensitivity = 1.0
    /// A tap on the free part of the screen fires. Off: this is a stealth game.
    var tapToFire = false
    /// PocketShaver's: a second finger presses while the first one steers.
    var twoFingerSteering = true
    var haptics = true
    /// The overlay's reminders of its three-finger swipes.
    var showHints = true
    /// 120 Hz where the display has it; costs battery.
    var highFrameRate = false
    /// Lines the 2D interface is laid out in; fewer = larger text. Read when
    /// the game starts.
    var interfaceLines = 600

    static var current: GameSettings = {
        guard let d = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(GameSettings.self, from: d) else { return GameSettings() }
        return s
    }() {
        didSet {
            guard current != oldValue, let d = try? JSONEncoder().encode(current) else { return }
            UserDefaults.standard.set(d, forKey: key)
        }
    }
    private static let key = "GameSettings"
}

extension GameSettings {
    /// A setting that is newer than the stored ones gets its default; the
    /// compiler's own decoder would throw all of them away.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ k: CodingKeys, _ v: inout T) throws { v = try c.decodeIfPresent(T.self, forKey: k) ?? v }
        self.init()
        try read(.lookSensitivity, &lookSensitivity)
        try read(.tapToFire, &tapToFire)
        try read(.twoFingerSteering, &twoFingerSteering)
        try read(.haptics, &haptics)
        try read(.showHints, &showHints)
        try read(.highFrameRate, &highFrameRate)
        try read(.interfaceLines, &interfaceLines)
    }
}
