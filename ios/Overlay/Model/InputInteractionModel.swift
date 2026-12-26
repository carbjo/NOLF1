//
//  InputInteractionModel.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2025-12-31.
//
//  NOLF: talks to the engine (NOLF1iOS_*) instead of the emulator's ADB. The
//  clipboard and the hover modes are gone with it; the second-finger click is in
//  App/TouchSteering.swift.
//  "Relative mouse mode" is not a setting here: the engine says when the game
//  flies the camera.
//

import UIKit
import Combine

@MainActor
class InputInteractionModel {
	enum Change {
		case viewChanged
		case latchChanged(SpecialButton, isOn: Bool)
	}

	enum HapticFeedback {
		case key
		case keysJoystick
		case none
	}

	private let keyFeedbackGenerator = UIImpactFeedbackGenerator(style: .soft)
	private let keysJoystickFeedbackGenerator = UIImpactFeedbackGenerator(style: .light)

	/// What the player looks at, as the engine reports it
	enum GameView: Int32 {
		case pointer = 0 // menus, dialogue choices
		case play = 1
		case cinematic = 2
	}

	private(set) var gameView = GameView.pointer

	/// The player flies the camera
	var isRelativeMouseModeEnabled: Bool {
		gameView == .play
	}

	private var latched = Set<SpecialButton>()
	private var latchPressTime = [SpecialButton: Date]()

	let changeSubject = PassthroughSubject<Change, Never>()

	static let shared = InputInteractionModel()

	private init() {
		gameView = GameView(rawValue: NOLF1iOS_View()) ?? .pointer
		NOLF1iOS_SetViewCallback { view in
			// Called on the main thread.
			MainActor.assumeIsolated { InputInteractionModel.shared.gameViewDidChange(GameView(rawValue: view) ?? .pointer) }
		}
	}

	private func gameViewDidChange(_ gameView: GameView) {
		guard gameView != self.gameView else {
			return
		}
		if isRelativeMouseModeEnabled {
			releaseAll()
		}
		self.gameView = gameView
		changeSubject.send(.viewChanged)
	}

	func releaseAll() {
		NOLF1iOS_ReleaseAll()
		for button in latched {
			changeSubject.send(.latchChanged(button, isOn: false))
		}
		latched.removeAll()
		latchPressTime.removeAll()
	}

	func isLatched(_ button: SpecialButton) -> Bool {
		latched.contains(button)
	}

	func handle(
		_ key: SDLKey,
		isDown: Bool,
		hapticFeedback: HapticFeedback = .none
	) {
		if let virtualKey = key.windowsVirtualKey {
			NOLF1iOS_Key(virtualKey, isDown)
		}
		if isDown {
			perform(hapticFeedback)
		}
	}

	/// The movement stick: commands, not keys, so that it needs no key binding.
	func handleMovement(_ key: SDLKey, isDown: Bool) {
		let command: Int32
		switch key {
		case .w: command = 0
		case .s: command = 1
		case .a: command = 13
		case .d: command = 14
		default: return
		}
		NOLF1iOS_Command(command, isDown)
		if isDown {
			perform(.keysJoystick)
		}
	}

	func handleClickFeedback() {
		perform(.key)
	}

	func handleScroll(isDown: Bool) {
		NOLF1iOS_Wheel(isDown ? -1 : 1)
	}

	func handle(_ button: SpecialButton, isDown: Bool) {
		if isDown {
			perform(.key)
		}

		switch button {
		case .menu:
			handle(SDLKey.escape, isDown: isDown)
		default:
			guard let command = button.command else {
				return
			}
			if button.latches {
				handleLatching(button, command: command, isDown: isDown)
			} else {
				NOLF1iOS_Command(command, isDown)
			}
		}
	}

	/// A tap turns it on or off; a press held longer lasts as long as the finger.
	private func handleLatching(_ button: SpecialButton, command: Int32, isDown: Bool) {
		if isDown {
			if latched.contains(button) {
				set(button, command: command, latched: false)
			} else {
				set(button, command: command, latched: true)
				latchPressTime[button] = Date()
			}
		} else if let pressTime = latchPressTime.removeValue(forKey: button),
				  latched.contains(button),
				  Date().timeIntervalSince(pressTime) > 0.4 {
			set(button, command: command, latched: false)
		}
	}

	private func set(_ button: SpecialButton, command: Int32, latched isOn: Bool) {
		if isOn {
			latched.insert(button)
		} else {
			latched.remove(button)
		}
		NOLF1iOS_Command(command, isOn)
		changeSubject.send(.latchChanged(button, isOn: isOn))
	}

	/// The finger moved this many points while steering the view.
	func handleLook(_ delta: CGVector) {
		look(delta, scale: 2)
	}

	func handleFireMouseJoystick(with delta: CGVector) {
		look(delta, scale: 3)
	}

	private func look(_ delta: CGVector, scale: Double) {
		guard isRelativeMouseModeEnabled else {
			return
		}
		let scale = scale * GameSettings.current.lookSensitivity
		NOLF1iOS_Look(Float(delta.dx * scale), Float(delta.dy * scale))
	}

	func handle(_ output: HiddenInputFieldOutput) {
		if let key = output.key {
			handle(key, isDown: true)
		}
		output.text.unicodeScalars
			.filter { $0.value >= 32 && $0.value < 127 }
			.forEach { NOLF1iOS_Char(Int32($0.value)) }
		if let key = output.key {
			// The engine keeps a key that is let go at once down for a frame.
			handle(key, isDown: false)
		}
	}

	private func perform(_ hapticFeedback: HapticFeedback) {
		switch hapticFeedback {
		case .key:
			if MiscellaneousSettings.current.keyHapticFeedback {
				keyFeedbackGenerator.impactOccurred()
			}
		case .keysJoystick:
			if MiscellaneousSettings.current.keysJoystickHapticFeedback {
				keysJoystickFeedbackGenerator.impactOccurred()
			}
		case .none:
			break
		}
	}
}
