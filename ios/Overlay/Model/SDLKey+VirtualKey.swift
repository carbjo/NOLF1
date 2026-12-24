//
//  SDLKey+VirtualKey.swift
//
//  NOLF: the engine takes Windows virtual keys, as the game's key handler does.
//

extension SDLKey {
	var windowsVirtualKey: Int32? {
		if rawValue.count == 1, let c = rawValue.unicodeScalars.first, c.value >= 97, c.value <= 122 {
			return Int32(c.value) - 32
		}
		switch self {
		case .n0: return 0x30
		case .n1: return 0x31
		case .n2: return 0x32
		case .n3: return 0x33
		case .n4: return 0x34
		case .n5: return 0x35
		case .n6: return 0x36
		case .n7: return 0x37
		case .n8: return 0x38
		case .n9: return 0x39
		case .backspace: return 0x08
		case .tab: return 0x09
		case .enter, .kpEnter: return 0x0D
		case .shift: return 0x10
		case .ctrl: return 0x11
		case .alt: return 0x12
		case .capslock: return 0x14
		case .escape: return 0x1B
		case .space: return 0x20
		case .pageup: return 0x21
		case .pagedown: return 0x22
		case .end: return 0x23
		case .home: return 0x24
		case .left: return 0x25
		case .up: return 0x26
		case .right: return 0x27
		case .down: return 0x28
		case .insert: return 0x2D
		case .delete: return 0x2E
		case .kp0: return 0x60
		case .kp1: return 0x61
		case .kp2: return 0x62
		case .kp3: return 0x63
		case .kp4: return 0x64
		case .kp5: return 0x65
		case .kp6: return 0x66
		case .kp7: return 0x67
		case .kp8: return 0x68
		case .kp9: return 0x69
		case .kpMultiply: return 0x6A
		case .kpPlus: return 0x6B
		case .kpMinus: return 0x6D
		case .kpPeriod: return 0x6E
		case .kpDivide: return 0x6F
		case .F1: return 0x70
		case .F2: return 0x71
		case .F3: return 0x72
		case .F4: return 0x73
		case .F5: return 0x74
		case .F6: return 0x75
		case .F7: return 0x76
		case .F8: return 0x77
		case .F9: return 0x78
		case .F10: return 0x79
		case .F11: return 0x7A
		case .F12: return 0x7B
		case .semicolon: return 0xBA
		case .equals, .plus: return 0xBB
		case .comma: return 0xBC
		case .minus: return 0xBD
		case .period: return 0xBE
		case .slash: return 0xBF
		case .backquote: return 0xC0
		case .leftsquarebracket: return 0xDB
		case .backslash: return 0xDC
		case .rightsquarebracket: return 0xDD
		case .quote: return 0xDE
		default: return nil
		}
	}
}
