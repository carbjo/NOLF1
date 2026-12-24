//
//  LocalNotification.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2025-12-13.
//

import NotificationCenter

enum LocalNotification: String {
	case enteredKeyboardModeWhileUsingHardwareKeyboard
	case layoutsReset // NOLF
	case layoutEditingRequested // NOLF

	static func send(_ notification: LocalNotification, object: Any? = nil) {
		NotificationCenter.default.post(
			.init(
				name: NSNotification.Name(notification.rawValue),
				object: object
			)
		)
	}

	static func observe(_ notification: LocalNotification, _ observer: Any, _ selector: Selector) {
		NotificationCenter.default.addObserver(
			observer,
			selector: selector,
			name: NSNotification.Name(notification.rawValue),
			object: nil
		)
	}
}

