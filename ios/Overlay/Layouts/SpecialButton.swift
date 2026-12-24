//
//  SpecialButton.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-01-02.
//
//  NOLF: the cases are the game's actions. They go to the engine as game
//  commands, so they keep working whatever keys the player has bound.
//

import Foundation

enum SpecialButton: String, Codable, CaseIterable {
	case fire
	case altFire
	case activate
	case reload
	case jump
	case crouch
	case run
	case nextWeapon
	case previousWeapon
	case nextAmmo
	case zoomIn
	case zoomOut
	case flashlight
	case holster
	case inventory
	case objectives
	case turnAround
	case centerView
	case quickSave
	case quickLoad
	case menu

	var label: String {
		switch self {
		case .fire: "Fire"
		case .altFire: "Alt-fire"
		case .activate: "Use"
		case .reload: "Reload"
		case .jump: "Jump"
		case .crouch: "Crouch"
		case .run: "Walk / run"
		case .nextWeapon: "Next weapon"
		case .previousWeapon: "Previous weapon"
		case .nextAmmo: "Next ammo"
		case .zoomIn: "Zoom in"
		case .zoomOut: "Zoom out"
		case .flashlight: "Flashlight"
		case .holster: "Holster"
		case .inventory: "Gear"
		case .objectives: "Objectives"
		case .turnAround: "Turn around"
		case .centerView: "Center view"
		case .quickSave: "Quick save"
		case .quickLoad: "Quick load"
		case .menu: "Menu"
		}
	}

	var explanation: String {
		switch self {
		case .fire: "Fires the weapon. Keep the finger down and drag to aim at the same time."
		case .altFire: "The weapon's second way of firing, where it has one. Drag to aim."
		case .activate: "Opens doors, picks things up, searches bodies, talks to people."
		case .crouch: "Tap to crouch and tap again to stand up, or hold for as long as you want to crouch. Also swims and climbs down."
		case .jump: "Jumps. Also swims and climbs up."
		case .run: "Tap to switch between walking and running. Walking is quieter."
		case .objectives: "Tap to show the mission's objectives, tap again to hide them."
		case .menu: "Opens the game's menu, and goes back in it."
		default: "The game's \"\(label)\" action."
		}
	}

	/// SF Symbol on the button.
	var symbolName: String {
		switch self {
		case .fire: "scope"
		case .altFire: "burst"
		case .activate: "hand.tap"
		case .reload: "arrow.clockwise"
		case .jump: "arrow.up"
		case .crouch: "arrow.down.to.line"
		case .run: "hare"
		case .nextWeapon: "chevron.right.2"
		case .previousWeapon: "chevron.left.2"
		case .nextAmmo: "arrow.triangle.2.circlepath"
		case .zoomIn: "plus.magnifyingglass"
		case .zoomOut: "minus.magnifyingglass"
		case .flashlight: "flashlight.on.fill"
		case .holster: "hand.raised"
		case .inventory: "briefcase"
		case .objectives: "list.bullet.clipboard"
		case .turnAround: "arrow.uturn.down"
		case .centerView: "eye"
		case .quickSave: "square.and.arrow.down"
		case .quickLoad: "square.and.arrow.up"
		case .menu: "pause"
		}
	}

	/// The game's command number (NOLF/Shared/CommandIDs.h). Fire is the left
	/// mouse button instead, which also skips dialogue; Menu is the Escape key.
	var command: Int32? {
		switch self {
		case .menu: nil
		case .fire: 8
		case .altFire: 15
		case .activate: 2
		case .reload: 3
		case .turnAround: 4
		case .crouch: 5
		case .jump: 6
		case .run: 7
		case .nextAmmo: 60
		case .zoomIn: 61
		case .zoomOut: 62
		case .flashlight: 63
		case .quickSave: 64
		case .quickLoad: 65
		case .previousWeapon: 66
		case .nextWeapon: 67
		case .objectives: 69
		case .centerView: 72
		case .holster: 73
		case .inventory: 78
		}
	}

	/// Stays on after a tap: a thumb on the stick and one on the view leave none
	/// to hold it with.
	var latches: Bool { self == .crouch || self == .run || self == .objectives }

	/// Dragging on the button turns the view.
	var steers: Bool { self == .fire || self == .altFire }
}
