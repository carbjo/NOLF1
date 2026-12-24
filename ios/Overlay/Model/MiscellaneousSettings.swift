//
//  MiscellaneousSettings.swift
//
//  NOLF: what the overlay asks of PocketShaver's settings, answered from
//  GameSettings (the app's own settings screen).
//

import UIKit

struct MiscellaneousSettings {
	static var current: MiscellaneousSettings { .init() }

	var keyHapticFeedback: Bool { GameSettings.current.haptics }
	var keysJoystickHapticFeedback: Bool { false }
	var gestureHapticFeedback: Bool { GameSettings.current.haptics }
	var showHints: Bool { GameSettings.current.showHints }
	var keysJoystickDeadZone: CGFloat { 0.3 }
	var gamepadScrollSpeed: CGFloat { 0.4 }
	var gamepadScrollInverted: Bool { false }
	/// How often the mouse joystick reports, in Hz
	var joystickRate: CGFloat { 60 }
}
