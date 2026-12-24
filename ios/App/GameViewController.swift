// GameViewController.swift -- the game on screen.

import UIKit

final class GameView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
}

final class GameViewController: UIViewController {
    private let install: GameInstall
    private let game = GameView()
    private lazy var steering = TouchSteering(view: game)
    private lazy var overlay = OverlayViewController(gameView: game)

    init(_ install: GameInstall) {
        self.install = install
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    /// The joystick and the buttons are at the edges: one swipe there is play,
    /// it takes a second one to leave. ⚠️ Hiding the home indicator would undo
    /// this, so it is dimmed instead.
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        game.isMultipleTouchEnabled = true
        game.backgroundColor = .black
        game.isOpaque = true
        game.frame = view.bounds
        game.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(game)
        NOLF1iOS_SetLayer(Unmanaged.passUnretained(game.layer).toOpaque())

        embed(overlay)
        steering.isKeyboardShown = { [weak self] in self?.overlay.isShowingKeyboard ?? false }
        overlay.didBeginThreeFingerGesture = { [weak self] in self?.steering.cancel() }
        overlay.didEndKeyboardInput = { [weak self] in _ = self?.becomeFirstResponder() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let scale = view.window?.screen.nativeScale ?? UIScreen.main.nativeScale
        game.contentScaleFactor = scale
        NOLF1iOS_SetSize(Float(game.bounds.width), Float(game.bounds.height), Float(scale))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        startWhenLandscape(tries: 20)
    }

    // MARK: - touches the overlay has no button under (it passes them up)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { steering.began(touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { steering.moved(touches, event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { steering.ended(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { steering.cancel() }

    // MARK: - a hardware keyboard

    override var canBecomeFirstResponder: Bool { true }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) { forward(presses, down: true) }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) { forward(presses, down: false) }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { forward(presses, down: false) }

    private func forward(_ presses: Set<UIPress>, down: Bool) {
        for key in presses.compactMap(\.key) {
            if let k = SDLKey(fromHIDUsage: key.keyCode) { InputInteractionModel.shared.handle(k, isDown: down) }
            guard down, !key.modifierFlags.contains(.command), let c = key.characters.unicodeScalars.first,
                  key.characters.unicodeScalars.count == 1, (32..<127).contains(c.value) else { continue }
            NOLF1iOS_Char(Int32(c.value))
        }
    }

    // MARK: - the start

    /// ⚠️ The game lays its interface out to the shape it finds at the start,
    /// and right after a launch the window can still be upright for a moment.
    private func startWhenLandscape(tries: Int) {
        if game.bounds.width < game.bounds.height, tries > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.startWhenLandscape(tries: tries - 1) }
            return
        }
        do { try GameRunner.start(install) } catch {
            let a = UIAlertController(title: "The game could not start", message: error.localizedDescription, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            present(a, animated: true)
        }
    }
}
