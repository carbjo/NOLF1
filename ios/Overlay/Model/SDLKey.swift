//
//  SDLKey.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-05.
//

enum SDLKey: String, Codable, Hashable, CaseIterable {
	case a
	case b
	case c
	case d
	case e
	case f
	case g
	case h
	case i
	case j
	case k
	case l
	case m
	case n
	case o
	case p
	case q
	case r
	case s
	case t
	case u
	case v
	case w
	case x
	case y
	case z

	// Numbers above letter area on keyboard
	case paragraph
	case n1
	case n2
	case n3
	case n4
	case n5
	case n6
	case n7
	case n8
	case n9
	case n0

	case backquote
	case plus
	case minus
	case equals
	case leftsquarebracket
	case rightsquarebracket
	case backslash
	case semicolon
	case quote
	case comma
	case period
	case slash

	case tab
	case enter
	case space
	case backspace

	case delete
	case insert
	case home
	case end
	case pageup
	case pagedown

	case ctrl
	case shift
	case alt
	case cmd
	case capslock
	case numlockclear

	case up
	case down
	case left
	case right

	case escape

	case F1
	case F2
	case F3
	case F4
	case F5
	case F6
	case F7
	case F8
	case F9
	case F10
	case F11
	case F12

	case printscreen
	case scrollock
	case pause

	// Keypad keys
	case kp0
	case kp1
	case kp2
	case kp3
	case kp4
	case kp5
	case kp6
	case kp7
	case kp8
	case kp9
	case kpPeriod
	case kpPlus
	case kpMinus
	case kpMultiply
	case kpDivide
	case kpEnter
	case kpEquals

	case å
	case ä
	case ö
	case lessThan
}

extension SDLKey {

	var label: String {
		switch self {
		case .a: return "A"
		case .b: return "B"
		case .c: return "C"
		case .d: return "D"
		case .e: return "E"
		case .f: return "F"
		case .g: return "G"
		case .h: return "H"
		case .i: return "I"
		case .j: return "J"
		case .k: return "K"
		case .l: return "L"
		case .m: return "M"
		case .n: return "N"
		case .o: return "O"
		case .p: return "P"
		case .q: return "Q"
		case .r: return "R"
		case .s: return "S"
		case .t: return "T"
		case .u: return "U"
		case .v: return "V"
		case .w: return "W"
		case .x: return "X"
		case .y: return "Y"
		case .z: return "Z"
		case .paragraph: return "§"
		case .n1: return "1"
		case .n2: return "2"
		case .n3: return "3"
		case .n4: return "4"
		case .n5: return "5"
		case .n6: return "6"
		case .n7: return "7"
		case .n8: return "8"
		case .n9: return "9"
		case .n0: return "0"
		case .backquote: return "`"
		case .plus: return "+"
		case .minus: return "-"
		case .equals: return "="
		case .leftsquarebracket: return "["
		case .rightsquarebracket: return "]"
		case .backslash: return "\\"
		case .semicolon: return ":"
		case .quote: return "'"
		case .comma: return ","
		case .period: return "."
		case .slash: return "/"
		case .tab: return "⇥"
		case .enter: return "⏎"
		case .space: return "␣"
		case .backspace: return "⌫"
		case .delete: return "⌦"
		case .insert: return "Insert"
		case .home: return "Home"
		case .end: return "End"
		case .pageup: return "Pgup"
		case .pagedown: return "Pgdown"
		case .ctrl: return "Ctrl"
		case .shift: return "⇧"
		case .alt: return "Alt"
		case .cmd: return "⌘"
		case .capslock: return "⇪"
		case .numlockclear: return "Numclear"
		case .up: return "↑"
		case .down: return "↓"
		case .left: return "←"
		case .right: return "→"
		case .escape: return "Esc"
		case .F1: return "F1"
		case .F2: return "F2"
		case .F3: return "F3"
		case .F4: return "F4"
		case .F5: return "F5"
		case .F6: return "F6"
		case .F7: return "F7"
		case .F8: return "F8"
		case .F9: return "F9"
		case .F10: return "F10"
		case .F11: return "F11"
		case .F12: return "F12"
		case .printscreen: return "Print"
		case .scrollock: return "Lock"
		case .pause: return "Pause"
		case .kp0: return "kp0"
		case .kp1: return "kp1"
		case .kp2: return "kp2"
		case .kp3: return "kp3"
		case .kp4: return "kp4"
		case .kp5: return "kp5"
		case .kp6: return "kp6"
		case .kp7: return "kp7"
		case .kp8: return "kp8"
		case .kp9: return "kp9"
		case .kpPeriod: return "kp."
		case .kpPlus: return "kp+"
		case .kpMinus: return "kp-"
		case .kpMultiply: return "kp*"
		case .kpDivide: return "kp/"
		case .kpEnter: return "kp⏎"
		case .kpEquals: return "kp="
		case .å: return "å"
		case .ä: return "ä"
		case .ö: return "ö"
		case .lessThan: return "<"
		}
	}
}

// MARK: - UIKeyboardHIDUsage → SDLKey mapping

import UIKit

extension SDLKey {

	/// Map a `UIKeyboardHIDUsage` value from a physical key press to the
	/// corresponding `SDLKey`. Returns `nil` for unmapped HID codes.
	init?(fromHIDUsage usage: UIKeyboardHIDUsage) {
		switch usage {
		// Letters
		case .keyboardA: self = .a
		case .keyboardB: self = .b
		case .keyboardC: self = .c
		case .keyboardD: self = .d
		case .keyboardE: self = .e
		case .keyboardF: self = .f
		case .keyboardG: self = .g
		case .keyboardH: self = .h
		case .keyboardI: self = .i
		case .keyboardJ: self = .j
		case .keyboardK: self = .k
		case .keyboardL: self = .l
		case .keyboardM: self = .m
		case .keyboardN: self = .n
		case .keyboardO: self = .o
		case .keyboardP: self = .p
		case .keyboardQ: self = .q
		case .keyboardR: self = .r
		case .keyboardS: self = .s
		case .keyboardT: self = .t
		case .keyboardU: self = .u
		case .keyboardV: self = .v
		case .keyboardW: self = .w
		case .keyboardX: self = .x
		case .keyboardY: self = .y
		case .keyboardZ: self = .z

		// Digits
		case .keyboard0: self = .n0
		case .keyboard1: self = .n1
		case .keyboard2: self = .n2
		case .keyboard3: self = .n3
		case .keyboard4: self = .n4
		case .keyboard5: self = .n5
		case .keyboard6: self = .n6
		case .keyboard7: self = .n7
		case .keyboard8: self = .n8
		case .keyboard9: self = .n9

		// Symbols
		case .keyboardHyphen:              self = .minus
		case .keyboardEqualSign:           self = .equals
		case .keyboardOpenBracket:         self = .leftsquarebracket
		case .keyboardCloseBracket:        self = .rightsquarebracket
		case .keyboardBackslash:           self = .backslash
		case .keyboardSemicolon:           self = .semicolon
		case .keyboardQuote:               self = .quote
		case .keyboardComma:               self = .comma
		case .keyboardPeriod:              self = .period
		case .keyboardSlash:               self = .slash
		case .keyboardGraveAccentAndTilde: self = .backquote
		case .keyboardSpacebar:            self = .space

		// Modifiers
		case .keyboardLeftShift, .keyboardRightShift:     self = .shift
		case .keyboardLeftAlt, .keyboardRightAlt:         self = .alt
		case .keyboardLeftControl, .keyboardRightControl: self = .ctrl
		case .keyboardLeftGUI, .keyboardRightGUI:         self = .cmd
		case .keyboardCapsLock:                           self = .capslock

		// Function keys
		case .keyboardF1:  self = .F1
		case .keyboardF2:  self = .F2
		case .keyboardF3:  self = .F3
		case .keyboardF4:  self = .F4
		case .keyboardF5:  self = .F5
		case .keyboardF6:  self = .F6
		case .keyboardF7:  self = .F7
		case .keyboardF8:  self = .F8
		case .keyboardF9:  self = .F9
		case .keyboardF10: self = .F10
		case .keyboardF11: self = .F11
		case .keyboardF12: self = .F12

		// Navigation
		case .keyboardReturnOrEnter:     self = .enter
		case .keyboardDeleteOrBackspace: self = .backspace
		case .keyboardDeleteForward:     self = .delete
		case .keyboardTab:               self = .tab
		case .keyboardEscape:            self = .escape
		case .keyboardInsert:            self = .insert
		case .keyboardHome:              self = .home
		case .keyboardEnd:               self = .end
		case .keyboardPageUp:            self = .pageup
		case .keyboardPageDown:          self = .pagedown

		// Arrows
		case .keyboardUpArrow:    self = .up
		case .keyboardDownArrow:  self = .down
		case .keyboardLeftArrow:  self = .left
		case .keyboardRightArrow: self = .right

		// Keypad
		case .keypad0:         self = .kp0
		case .keypad1:         self = .kp1
		case .keypad2:         self = .kp2
		case .keypad3:         self = .kp3
		case .keypad4:         self = .kp4
		case .keypad5:         self = .kp5
		case .keypad6:         self = .kp6
		case .keypad7:         self = .kp7
		case .keypad8:         self = .kp8
		case .keypad9:         self = .kp9
		case .keypadPeriod:    self = .kpPeriod
		case .keypadPlus:      self = .kpPlus
		case .keypadHyphen:    self = .kpMinus
		case .keypadAsterisk:  self = .kpMultiply
		case .keypadSlash:     self = .kpDivide
		case .keypadEnter:     self = .kpEnter
		case .keypadEqualSign: self = .kpEquals

		default: return nil
		}
	}
}

