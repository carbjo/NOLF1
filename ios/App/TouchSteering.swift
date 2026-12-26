// TouchSteering.swift -- fingers on the free part of the screen.
//
// Both in menus and in play the first finger counts by how far it moves, not by
// where it is: a menu's pointer goes on from where it was left, as on a trackpad
// (PocketShaver's relative mouse mode).
//
// TWO-FINGER STEERING is PocketShaver's too: while the first finger steers, a
// second one anywhere presses and lets go. When the first finger leaves, the
// second carries the drag on.
//
// NOLF: in a menu a tap of one finger clicks where it lands, not where the
// pointer was. The menus are all big buttons. With two-finger steering off the
// finger is the mouse itself, with its button down.

import UIKit

@MainActor
final class TouchSteering {
    private enum Mode { case pointer, look }
    private enum Click { case none, waiting, pressed }

    /// The keyboard is up: two fingers scroll the picture then.
    var isKeyboardShown: () -> Bool = { false }

    private unowned let view: UIView
    private var model: InputInteractionModel { .shared }

    private var mode = Mode.pointer
    private var twoFingers = false

    private var steer: UITouch?
    private var steerBeganAt: TimeInterval = 0
    private var travelled: CGFloat = 0
    private var isTap = false               // the first finger did nothing else yet

    private var second: UITouch?
    private var click = Click.none
    private var pendingPress: DispatchWorkItem?

    init(view: UIView) { self.view = view }

    // MARK: - touches

    func began(_ touches: Set<UITouch>) {
        syncMode()
        // Of two that land together the left one steers.
        var new = touches.sorted { $0.location(in: view).x < $1.location(in: view).x }
        if steer == nil, !new.isEmpty { beginSteering(new.removeFirst()) }
        if twoFingers, steer != nil, second == nil, !new.isEmpty { beginSecond(new.removeFirst()) }
    }

    func moved(_ touches: Set<UITouch>, _ event: UIEvent?) {
        syncMode()
        if let t = steer, touches.contains(t) { steerMoved(t) }
        // The first finger left: the second steers, and still holds the button.
        if steer == nil, let t = second, touches.contains(t) { move(delta(t)) }
    }

    func ended(_ touches: Set<UITouch>) {
        syncMode()
        if let t = second, touches.contains(t) { endSecond() }
        if let t = steer, touches.contains(t) { endSteering(t) }
    }

    /// The fingers turned out to be part of something else.
    func cancel() {
        stopWaiting()
        release()
        click = .none
        steer = nil
        second = nil
    }

    /// The game went from a menu into play or back under the fingers.
    private func syncMode() {
        let now: Mode = model.isRelativeMouseModeEnabled ? .look : .pointer
        guard now != mode else { return }
        stopWaiting()
        release()
        mode = now
        isTap = false
    }

    // MARK: - the first finger

    private func beginSteering(_ t: UITouch) {
        steer = t
        steerBeganAt = t.timestamp
        travelled = 0
        isTap = second == nil
        if second == nil { twoFingers = GameSettings.current.twoFingerSteering && !isKeyboardShown() }
        guard mode == .pointer, !twoFingers else { return }
        // One finger only: it is the mouse with its button down.
        point(t.location(in: view))
        wait(0.06)
    }

    private func steerMoved(_ t: UITouch) {
        let d = delta(t)
        travelled += d.abs
        if mode == .pointer, !twoFingers { point(t.location(in: view)) } else { move(d) }
    }

    private func endSteering(_ t: UITouch) {
        steer = nil
        if mode == .pointer, !twoFingers {
            point(t.location(in: view))
            let waiting = click == .waiting
            stopWaiting()
            if waiting { press() }
            release()
            return
        }
        guard isTap, travelled < 8, t.timestamp - steerBeganAt < (mode == .look ? 0.25 : 0.4) else { return }
        if mode == .pointer {
            point(t.location(in: view))
            clickBriefly()
        } else if GameSettings.current.tapToFire {
            clickBriefly()
        }
    }

    // MARK: - the second finger

    private func beginSecond(_ t: UITouch) {
        second = t
        isTap = false
        // Held back a moment, for the third finger of a swipe to arrive; longer
        // when the first has only just landed.
        wait(t.timestamp - steerBeganAt < 0.15 ? 0.12 : 0.06)
    }

    private func endSecond() {
        let waiting = click == .waiting
        stopWaiting()
        if waiting { clickBriefly() }
        release()
        second = nil
    }

    // MARK: - steering

    private func move(_ d: CGVector) {
        switch mode {
        case .look:    model.handleLook(d)
        case .pointer: NOLF1iOS_PointerBy(Float(d.dx), Float(d.dy))
        }
    }

    private func point(_ p: CGPoint) {
        NOLF1iOS_Pointer(Float(p.x), Float(p.y))
    }

    private func delta(_ t: UITouch) -> CGVector {
        let a = t.precisePreviousLocation(in: view), b = t.preciseLocation(in: view)
        return CGVector(dx: b.x - a.x, dy: b.y - a.y)
    }

    // MARK: - the button: the mouse's in a menu, Fire in play

    private func wait(_ time: TimeInterval) {
        pendingPress?.cancel()
        click = .waiting
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.click == .waiting else { return }
            self.syncMode()
            if self.click == .waiting { self.press() }
        }
        pendingPress = w
        DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: w)
    }

    private func stopWaiting() {
        pendingPress?.cancel()
        pendingPress = nil
        if click == .waiting { click = .none }
    }

    private func press() {
        click = .pressed
        set(true)
    }

    private func release() {
        guard click == .pressed else { return }
        click = .none
        set(false)
    }

    private func clickBriefly() {
        set(true)
        guard mode == .look else { return set(false) }
        // Long enough for a frame to see it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            if let self, self.mode == .look, self.click == .pressed { return }
            InputInteractionModel.shared.handle(SpecialButton.fire, isDown: false)
        }
    }

    private func set(_ down: Bool) {
        switch mode {
        case .look:
            model.handle(SpecialButton.fire, isDown: down)
        case .pointer:
            if down, second != nil { model.handleClickFeedback() }
            NOLF1iOS_MouseButton(0, down)
        }
    }
}
