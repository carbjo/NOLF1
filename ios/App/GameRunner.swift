// GameRunner.swift -- runs the engine on a thread of its own.
//
// ⚠️ NOT ON THE MAIN THREAD, for two reasons: UIKit's run loop cannot be pumped
// from inside a game loop as the Mac port pumps AppKit's, and the main thread's
// stack is 1 MB on iOS where the engine was written for 8.
//
// ⚠️ ONCE PER PROCESS, as on the Mac: neither the engine's globals nor the game
// module are reset when NOLF1_Main returns. So the app ends with the game.

import AVFAudio
import UIKit

enum GameRunner {
    private(set) static var started = false

    static func start(_ install: GameInstall) throws {
        precondition(Thread.isMainThread)
        guard !started else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: Paths.profile, withIntermediateDirectories: true)
        let dirs = try install.directoriesForEngine()

        var env = [
            "NOLF_GAME_DIR": dirs.map(\.path).joined(separator: ":"),
            "NOLF_SERVER": Paths.gameModule.path,
            "LT_WINDOW": "1", "LT_REALTIME": "1", "LT_METAL": "1",
            "LT_LINES": String(GameSettings.current.interfaceLines),
            // The engine keeps the interface at 600 lines unless told otherwise.
            "LT_HUDLINES": String(GameSettings.current.interfaceLines),
            "LT_MAXFPS": String(GameSettings.current.highFrameRate ? UIScreen.main.maximumFramesPerSecond : 60),
        ]
        // What a test run or a scheme sets wins (SIMCTL_CHILD_LT_...=).
        for (k, v) in ProcessInfo.processInfo.environment where k.hasPrefix("LT_") || k.hasPrefix("NOLF_") { env[k] = v }
        for (k, v) in env { setenv(k, v, 1) }
        fm.changeCurrentDirectoryPath(Paths.profile.path)

        // The ring switch silences the game, and it stops other apps' music.
        try? AVAudioSession.sharedInstance().setCategory(.soloAmbient)
        try? AVAudioSession.sharedInstance().setActive(true)

        redirectOutput()
        started = true
        UIApplication.shared.isIdleTimerDisabled = true

        let thread = Thread {
            var argv: [UnsafeMutablePointer<CChar>?] = [strdup("NOLF"), nil]
            let rc = NOLF1_Main(1, &argv)
            fflush(stdout); fflush(stderr)
            exit(rc)
        }
        thread.name = "NOLF engine"
        thread.stackSize = 16 << 20
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// The engine's report goes to a file the player can open in Files.
    private static func redirectOutput() {
        let fm = FileManager.default
        try? fm.removeItem(at: Paths.previousLog)
        try? fm.moveItem(at: Paths.log, to: Paths.previousLog)
        let fd = Darwin.open(Paths.log.path, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND, 0o644)
        guard fd >= 0 else { return }
        dup2(fd, STDOUT_FILENO); dup2(fd, STDERR_FILENO); Darwin.close(fd)
    }

    // MARK: - leaving and coming back

    private static var wasInBackground = false

    @MainActor static func willResignActive() {
        guard started else { return }
        InputInteractionModel.shared.releaseAll()
        NOLF1iOS_SetPaused(true)
    }

    static func didEnterBackground() {
        guard started else { return }
        wasInBackground = true
        // A level that is loading reaches its next frame late: ask for time.
        var task = UIBackgroundTaskIdentifier.invalid
        let end = { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
        task = UIApplication.shared.beginBackgroundTask(withName: "parking the game") { end() }
        DispatchQueue.global(qos: .userInitiated).async {
            _ = NOLF1iOS_WaitParked(25)
            DispatchQueue.main.async { end() }
        }
    }

    @MainActor static func didBecomeActive() {
        guard started else { return }
        // Back from another app into the game's menu, not into a gunfight.
        if wasInBackground, InputInteractionModel.shared.gameView == .play {
            InputInteractionModel.shared.handle(SDLKey.escape, isDown: true)
            InputInteractionModel.shared.handle(SDLKey.escape, isDown: false)
        }
        wasInBackground = false
        NOLF1iOS_SetPaused(false)
    }
}
