// TouchSteering.swift -- fingers on the free part of the screen.
//
// In a menu the first finger is the mouse, in play it turns the view, by how
// far it moves and not by where it is.
//
// TWO-FINGER STEERING is PocketShaver's (its hover modes and "second finger
// click"): while the first finger steers, a second one anywhere presses and
// lets go. In a menu the pointer keeps a distance from the first finger, so the
// thumb does not cover it, and a quick swipe of the second finger changes that
// distance. When the first finger leaves, the second carries the drag on.
//
// NOLF: a tap of one finger, which PocketShaver ignores while hovering, clicks
// where it lands. The menus are all big buttons.

import UIKit

@MainActor
final class TouchSteering {
    private enum Mode { case pointer, look }
    private enum Click { case none, waiting, pressed, over }

    /// Where the pointer is, seen from the finger.
    private struct Offset: Equatable {
        /// To the side (towards the middle of the screen), or straight above.
        var aside = true
        var high = true

        /// The sizes are PocketShaver's.
        func vector(in size: CGSize, fromLeft: Bool) -> CGVector {
            let x = size.width * 0.33, y = size.height * 0.33
            return CGVector(dx: aside ? (fromLeft ? x : -x) : 0,
                            dy: aside ? (high ? -y : y * 0.4) : (high ? -y * 1.25 : -y * 0.43))
        }
    }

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
    private var secondBeganAt: TimeInterval = 0
    private var secondTravel = CGVector.zero
    private var click = Click.none
    private var pendingPress: DispatchWorkItem?

    private var pointer = CGPoint.zero      // points of the view
    private var hovering = false
    private var fromLeft = true
    private var offset = Offset()
    private var shownOffset = CGVector.zero // on its way to `offset`
    private var glide: Timer?

    init(view: UIView) { self.view = view }

    // MARK: - touches

    func began(_ touches: Set<UITouch>) {
        syncMode()
        // Of two that land together the left one steers.
        var new = touches.sorted { $0.location(in: view).x < $1.location(in: view).x }
        if steer == nil, second == nil || mode == .look, !new.isEmpty { beginSteering(new.removeFirst()) }
        if twoFingers, steer != nil, second == nil, !new.isEmpty { beginSecond(new.removeFirst()) }
    }

    func moved(_ touches: Set<UITouch>, _ event: UIEvent?) {
        syncMode()
        if let t = steer, touches.contains(t) { steerMoved(t) }
        if let t = second, touches.contains(t) { secondMoved(t) }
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
        hovering = false
        glide?.invalidate()
    }

    /// The game went from a menu into play or back under the fingers.
    private func syncMode() {
        let now: Mode = model.isRelativeMouseModeEnabled ? .look : .pointer
        guard now != mode else { return }
        stopWaiting()
        release()
        glide?.invalidate()
        if second != nil { click = .over }
        mode = now
        isTap = false
        hovering = false
    }

    // MARK: - the first finger

    private func beginSteering(_ t: UITouch) {
        steer = t
        steerBeganAt = t.timestamp
        travelled = 0
        isTap = second == nil
        hovering = false
        if second == nil { twoFingers = GameSettings.current.twoFingerSteering && !isKeyboardShown() }
        guard mode == .pointer, !twoFingers else { return }
        // One finger only: it is the mouse with its button down.
        point(t.location(in: view))
        wait(0.06)
    }

    private func steerMoved(_ t: UITouch) {
        let d = delta(t)
        travelled += d.abs
        switch mode {
        case .look:
            model.handleLook(d)
        case .pointer where !twoFingers:
            point(t.location(in: view))
        case .pointer:
            if !hovering, travelled > 10 || !isTap { beginHovering(t) }
            if hovering { hover(t) }
        }
    }

    private func endSteering(_ t: UITouch) {
        defer {
            steer = nil
            hovering = false
            glide?.invalidate()
        }
        guard mode == .pointer else {
            if isTap, GameSettings.current.tapToFire, travelled < 8, t.timestamp - steerBeganAt < 0.25 { clickBriefly() }
            return
        }
        if twoFingers {
            guard isTap, !hovering else { return }
            point(t.location(in: view))
            clickBriefly()
        } else {
            point(t.location(in: view))
            let waiting = click == .waiting
            stopWaiting()
            if waiting { press() }
            release()
            click = .none
        }
    }

    // MARK: - the second finger

    private func beginSecond(_ t: UITouch) {
        second = t
        secondBeganAt = t.timestamp
        secondTravel = .zero
        isTap = false
        if mode == .pointer, !hovering, let s = steer {
            beginHovering(s)
            hover(s)
        }
        // Held back a moment, for the third finger of a swipe to arrive; longer
        // when the first has only just landed.
        wait(t.timestamp - steerBeganAt < 0.15 ? 0.12 : 0.06)
    }

    private func secondMoved(_ t: UITouch) {
        let d = delta(t)
        if steer == nil {
            // The first finger left: this one steers, and still holds the button.
            if mode == .look { model.handleLook(d) }
            else { point(CGPoint(x: pointer.x + d.dx, y: pointer.y + d.dy)) }
            return
        }
        guard mode == .pointer, click == .waiting else { return }
        let wasStill = secondTravel.abs <= 3
        secondTravel += d
        if secondTravel.abs > 50 {
            stopWaiting()
            click = .over
            swipe(secondTravel)
        } else if wasStill, secondTravel.abs > 3 {
            wait(0.15)      // a swipe or an unsteady press: a little more time
        }
    }

    private func endSecond() {
        let waiting = click == .waiting
        stopWaiting()
        if waiting { clickBriefly() }
        release()
        click = .none
        second = nil
    }

    // MARK: - the pointer beside the finger

    private func beginHovering(_ t: UITouch) {
        hovering = true
        fromLeft = t.location(in: view).x < view.bounds.midX
        glide?.invalidate()
        shownOffset = offset.vector(in: view.bounds.size, fromLeft: fromLeft)
    }

    private func hover(_ t: UITouch) {
        let p = t.location(in: view)
        point(CGPoint(x: p.x + shownOffset.dx, y: p.y + shownOffset.dy))
    }

    /// Up and down: far from the finger or near. Sideways: beside it or above.
    private func swipe(_ d: CGVector) {
        let along = d.dx / d.abs, up = -d.dy / d.abs
        var to = offset
        let eighth: CGFloat = 0.383         // sin 22.5: eight directions
        if Swift.abs(up) > eighth { to.high = up > 0 }
        if Swift.abs(along) > eighth { to.aside = (along > 0) == fromLeft }
        guard to != offset else { return }
        offset = to
        model.handleClickFeedback()

        let from = shownOffset, goal = to.vector(in: view.bounds.size, fromLeft: fromLeft)
        let start = CACurrentMediaTime(), time = 0.107
        glide?.invalidate()
        glide = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                let k = min(1, (CACurrentMediaTime() - start) / time)
                self.shownOffset = CGVector(dx: from.dx + (goal.dx - from.dx) * k, dy: from.dy + (goal.dy - from.dy) * k)
                if self.hovering, let t = self.steer { self.hover(t) }
                if k >= 1 { timer.invalidate() }
            }
        }
    }

    private func point(_ p: CGPoint) {
        let b = view.bounds
        pointer = CGPoint(x: min(max(p.x, 0), b.maxX), y: min(max(p.y, 0), b.maxY))
        NOLF1iOS_Pointer(Float(pointer.x), Float(pointer.y))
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
