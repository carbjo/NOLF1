//
//  GamepadButtonBrowserModel.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-08-03.
//

import Foundation

enum GamepadAssignResult {
	case assignment(GamepadButtonAssignment)
	case unassign
	case cancel
}

struct GamepadAssignEntry {
	let identifier: String
	let assignment: GamepadButtonAssignment
}

enum GamepadButtonBrowserOption {
	case assignEntry(GamepadAssignEntry)
	case keysJoystick
	case selectionWheelButton
	case selectionWheelButtonWithNumbersTemplate
}

class GamepadButtonBrowserModel {
	private let originalList: [GamepadButtonBrowserOption]
	private(set) var results: [GamepadButtonBrowserOption]
	private(set) var searchString = ""

	init(
		gamepadButtonSize: GamepadButtonSize
	) {
		let joystick: [GamepadButtonBrowserOption]
		let selectionWheelButton: [GamepadButtonBrowserOption]
		switch gamepadButtonSize {
		case .regular:
			joystick = [
				GamepadButtonBrowserOption(GamepadButtonAssignment.joystick(.mouse)),
				.keysJoystick
			]
			selectionWheelButton = [
				.selectionWheelButtonWithNumbersTemplate,
				.selectionWheelButton
			]
		case .small:
			joystick = []
			selectionWheelButton = []
		}
		let scrollTrackpad = [GamepadButtonBrowserOption(.gamepadScrollTrackpad)]
		let specialKeys = SpecialButton.allCases.map({ GamepadButtonAssignment.specialButton($0) }).map(GamepadButtonBrowserOption.init)
		let sdlKeys = SDLKey.allCases.map({ GamepadButtonAssignment.key($0) }).map(GamepadButtonBrowserOption.init)
		originalList = (joystick + selectionWheelButton + scrollTrackpad + specialKeys + sdlKeys) + alternativeNames
		results = originalList
	}

	func input(searchString: String) {
		self.searchString = searchString

		if searchString.isEmpty {
			results = originalList
			return
		}

		results = originalList
			.filter({ $0.identifier.lowercased().hasPrefix(searchString) })
			.sorted(by: { lhs, rhs in
				lhs.identifier.count < rhs.identifier.count
			})
	}

	func reset() {
		input(searchString: "")
	}
}

extension GamepadButtonBrowserOption {
	init(_ assignEntry: GamepadAssignEntry) {
		self = .assignEntry(assignEntry)
	}

	init(_ buttonAssignment: GamepadButtonAssignment) {
		self = .assignEntry(.init(buttonAssignment))
	}

	var identifier: String {
		switch self {
		case .assignEntry(let gamepadAssignEntry):
			gamepadAssignEntry.identifier
		case .keysJoystick:
			"Joystick (keys)"
		case .selectionWheelButton:
			"Selection wheel (custom)"
		case .selectionWheelButtonWithNumbersTemplate:
			"Selection wheel (numbers)"
		}
	}

	var description: String {
		switch self {
		case .assignEntry(let gamepadAssignEntry):
			gamepadAssignEntry.assignment.description
		case .keysJoystick:
			"Joystick emulating pressing keys. Configurable in next step."
		case .selectionWheelButton:
			"Selection wheel (multiple choice) button. Configurable in next step."
		case .selectionWheelButtonWithNumbersTemplate:
			"Selection wheel (multiple choice) button. Configurable in next step and pre-populated with numbers 0-9."
		}
	}
}

extension GamepadButtonAssignment {
	var identifier: String {
		switch self {
		case .key(let sdlKey):
			switch sdlKey {
			case .tab: return "Tab"
			case .enter: return "Enter"
			case .space: return "Space"
			case .backspace: return "Backspace"
			case .delete: return "Delete"
			case .shift: return "Shift"
			case .cmd: return "Cmd"
			case .capslock: return "Capslock"
			case .up: return "Up"
			case .down: return "Down"
			case .left: return "Left"
			case .right: return "Right"
			case .kp0: return "0 (keypad)"
			case .kp1: return "1 (keypad)"
			case .kp2: return "2 (keypad)"
			case .kp3: return "3 (keypad)"
			case .kp4: return "4 (keypad)"
			case .kp5: return "5 (keypad)"
			case .kp6: return "6 (keypad)"
			case .kp7: return "7 (keypad)"
			case .kp8: return "8 (keypad)"
			case .kp9: return "9 (keypad)"
			case .kpPeriod: return ". (keypad)"
			case .kpPlus: return "+ (keypad)"
			case .kpMinus: return "- (keypad)"
			case .kpMultiply: return "* (keypad)"
			case .kpDivide: return "/ (keypad)"
			case .kpEquals: return "= (keypad)"
			case .kpEnter: return "Enter (keypad)"
			case .paragraph: return "Paragraph"
			default:
				return sdlKey.label
			}
		case .specialButton(let specialButton):
			return specialButton.label
		case .joystick(let joystickType):
			switch joystickType {
			case .mouse:
				return "Joystick (mouse)"
			case .keys:
				fatalError("Should never happen")
			}
		case .selectionWheelButton(let selectionWheelButtonConfig):
			return selectionWheelButtonConfig.buttonName
		case .gamepadScrollTrackpad:
			return "Scroll"
		}
	}

	var description: String {
		switch self {
		case .key:
			return "The key \(identifier)."
		case .specialButton(let specialButton):
			return specialButton.explanation
		case .joystick(let joystickType):
			switch joystickType {
			case .mouse:
				return "Joystick that turns the view. Dragging on the free part of the screen does that too."
			case .keys:
				fatalError("Should never happen")
			}
		case .selectionWheelButton:
			fatalError("Should never happen")
		case .gamepadScrollTrackpad:
			return "A scroll trackpad. Expands when pressed. Drag up and down inside to zoom, as the mouse wheel does."
		}
	}
}

extension GamepadAssignEntry {
	init(_ buttonAssignment: GamepadButtonAssignment) {
		identifier = buttonAssignment.identifier
		self.assignment = buttonAssignment
	}
}

private let alternativeNames: [GamepadButtonBrowserOption] = [
	.init(identifier: "Return", assignment: .key(.enter)),
	.init(identifier: "Blankspace", assignment: .key(.space)),
	.init(identifier: "Command", assignment: .key(.cmd)),
	.init(identifier: "Apple key", assignment: .key(.cmd)),
	.init(identifier: "Dot", assignment: .key(.kpPeriod)),
	.init(identifier: "Period", assignment: .key(.kpPeriod)),
	.init(identifier: "Plus", assignment: .key(.kpPlus)),
	.init(identifier: "Minus", assignment: .key(.kpMinus)),
	.init(identifier: "Star", assignment: .key(.kpMultiply)),
	.init(identifier: "Multiply", assignment: .key(.kpMultiply)),
	.init(identifier: "Slash", assignment: .key(.kpDivide)),
	.init(identifier: "Forwardslash", assignment: .key(.kpDivide)),
	.init(identifier: "Equals", assignment: .key(.kpEquals)),
	.init(identifier: "Control", assignment: .key(.ctrl)),
	.init(identifier: "Opt", assignment: .key(.alt)),
	.init(identifier: "Option", assignment: .key(.alt)),
	.init(identifier: "Escape", assignment: .key(.escape)),
	.init(identifier: "Scrollock", assignment: .key(.scrollock)),
	.init(identifier: "Less than", assignment: .key(.lessThan)),
	.init(identifier: "Shoot", assignment: .specialButton(.fire)),
	.init(identifier: "Activate", assignment: .specialButton(.activate)),
	.init(identifier: "Open", assignment: .specialButton(.activate)),
	.init(identifier: "Duck", assignment: .specialButton(.crouch)),
	.init(identifier: "Inventory", assignment: .specialButton(.inventory)),
	.init(identifier: "Gadgets", assignment: .specialButton(.inventory)),
	.init(identifier: "Save", assignment: .specialButton(.quickSave)),
	.init(identifier: "Load", assignment: .specialButton(.quickLoad)),
	.init(identifier: "Pause", assignment: .specialButton(.menu))
].map(GamepadButtonBrowserOption.init)
