//
//  Gamepad.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-28.
//

import UIKit

enum GamepadSide: Codable, Equatable, Hashable {
	case left
	case right
}

struct GamepadButtonPosition: Codable, Equatable, Hashable {
	let side: GamepadSide
	let row: Int
	let index: Int
}

enum GamepadButtonAssignment: Codable, Equatable, Hashable {
	case key(SDLKey)
	case specialButton(SpecialButton)
	case joystick(JoystickConfig)
	case selectionWheelButton(SelectionWheelButtonConfig)
	case gamepadScrollTrackpad
}

struct GamepadButtonMapping: Codable, Equatable, Hashable {
	let position: GamepadButtonPosition
	let assignment: GamepadButtonAssignment
}

enum GamepadVisibilitySetting: Codable, Equatable, Hashable {
	case both
	case portraitOnly
	case landscapeOnly
}

struct GamepadSideButtonPosition: Codable, Equatable, Hashable {
	let layout: GamepadSideButtonLayout
	let index: Int
}

struct GamepadSideButtonMapping: Codable, Equatable, Hashable {
	let position: GamepadSideButtonPosition
	let assignment: GamepadButtonAssignment
}

enum GamepadConfigError: Error {
	case joystickHasNoLayoutSpace
	case joystickAtBottomRow
	case joystickAtRightEdge
}

extension GamepadVisibilitySetting {
	var label: String {
		switch self {
		case .both:
			"Both modes"
		case .portraitOnly:
			"Portrait only"
		case .landscapeOnly:
			"Landscape only"
		}
	}
}

extension GamepadConfig {
	static var emptyLayout: GamepadConfig {
		GamepadConfig(
			name: "Empty layout",
			mappings: [],
			visibilitySetting: .both
		)
	}

	// NOLF: the game's own layouts. Rows count from the bottom, indices from the
	// screen's edge. The middle and the top stay free for turning the view.

	private static let movementStick = GamepadButtonAssignment.joystick(
		.keys(.init(keys: .movement, directions: .eightWay, size: .regular))
	)

	private static let weaponWheel = GamepadButtonAssignment.selectionWheelButton(
		.init(
			buttonName: "Wep",
			assignments: [.n1, .n2, .n3, .n4, .n5, .n6, .n7, .n8, .n9, .n0].map(SelectionWheelButtonAssignment.sdlKey)
		)
	)

	private static func left(_ row: Int, _ index: Int, _ assignment: GamepadButtonAssignment) -> GamepadButtonMapping {
		.init(position: .init(side: .left, row: row, index: index), assignment: assignment)
	}

	private static func right(_ row: Int, _ index: Int, _ assignment: GamepadButtonAssignment) -> GamepadButtonMapping {
		.init(position: .init(side: .right, row: row, index: index), assignment: assignment)
	}

	private static func side(_ layout: GamepadSideButtonLayout, _ index: Int, _ button: SpecialButton) -> GamepadSideButtonMapping {
		.init(position: .init(layout: layout, index: index), assignment: .specialButton(button))
	}

	/// Look by dragging anywhere that is free.
	private static let dragMappings: [GamepadButtonMapping] = [
		left(1, 0, movementStick),
		left(2, 0, weaponWheel),
		right(1, 0, .specialButton(.fire)),
		right(1, 1, .specialButton(.activate)),
		right(0, 0, .specialButton(.jump)),
		right(0, 1, .specialButton(.crouch)),
		right(2, 0, .specialButton(.reload)),
		right(2, 1, .specialButton(.altFire))
	]

	/// Look with a second stick.
	private static let twoStickMappings: [GamepadButtonMapping] = [
		left(1, 0, movementStick),
		left(2, 0, .specialButton(.fire)),
		left(2, 1, weaponWheel),
		right(1, 1, .joystick(.mouse)),
		right(2, 0, .specialButton(.activate)),
		right(2, 1, .specialButton(.reload)),
		right(3, 0, .specialButton(.jump)),
		right(3, 1, .specialButton(.crouch))
	]

	@MainActor
	static var defaultLayouts: [GamepadConfig] {
		// Two buttons in each corner beside the notch, one, or none at all
		let sideMappings: [GamepadSideButtonMapping]?
		let extraMappings: [GamepadButtonMapping]
		if !GamepadSideButtonLayout.isSupported {
			sideMappings = nil
			extraMappings = [
				left(3, 0, .specialButton(.menu)),
				right(3, 0, .specialButton(.inventory))
			]
		} else if GamepadSideButtonLayout.numberOfSlots < 2 {
			sideMappings = [
				side(.topLeft, 0, .menu),
				side(.topRight, 0, .inventory),
				side(.bottomLeft, 0, .run),
				side(.bottomRight, 0, .nextWeapon)
			]
			extraMappings = []
		} else {
			sideMappings = [
				side(.topLeft, 0, .menu),
				side(.topLeft, 1, .quickSave),
				side(.topRight, 0, .inventory),
				side(.topRight, 1, .objectives),
				side(.bottomLeft, 0, .run), // The game shows the health below it
				side(.bottomRight, 0, .zoomIn),
				side(.bottomRight, 1, .zoomOut)
			]
			extraMappings = []
		}

		// Without corner buttons the second layout needs its top row for jump and crouch
		let twoStickExtras = extraMappings.filter { $0.position.side == .left }
		return [
			GamepadConfig(
				name: "Drag to look",
				mappings: dragMappings + extraMappings,
				sideButtonMappings: sideMappings,
				visibilitySetting: .both
			),
			GamepadConfig(
				name: "Two sticks",
				mappings: twoStickMappings + twoStickExtras,
				sideButtonMappings: sideMappings,
				visibilitySetting: .both
			)
		]
	}
}
