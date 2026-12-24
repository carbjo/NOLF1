// Paths.swift -- where things are on iOS. The importer (launcher/DiscImport.swift,
// GameInstall.swift) is shared with the Mac launcher and asks for these by name.

import Foundation

enum Paths {
    /// ⚠️ The engine builds this path itself, from $HOME, for the player's
    /// settings (ltbindings.cpp LTConfig_Dir): the two must agree.
    static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NOLF1", isDirectory: true)
    }
    /// The working directory of a run: the game's saves.
    static var profile: URL { support.appendingPathComponent("Profile", isDirectory: true) }
    /// The game as imported in the app.
    static var gameData: URL { support.appendingPathComponent("Game Data", isDirectory: true) }
    static var startupList: URL { support.appendingPathComponent("StartupList", isDirectory: true) }
    /// What the Files app shows as "NOLF": the player may put the game here.
    static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    static var log: URL { documents.appendingPathComponent("NOLF log.txt") }
    static var previousLog: URL { documents.appendingPathComponent("NOLF log (previous).txt") }
    static var gameModule: URL { Bundle.main.bundleURL.appendingPathComponent("Frameworks/libnolfobject.dylib") }

    /// Where a game may be, best first.
    static var candidates: [URL] { [gameData, documents] }
}
