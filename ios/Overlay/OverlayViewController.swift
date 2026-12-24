//
//  OverlayViewController.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-03.
//

import UIKit
import Combine
import SwiftUI

enum OverlayState {
	case normal
	case showingKeyboard
	case showingGamepad
	case editingGamepad
}

class OverlayViewController: UIViewController {

	var isShowingKeyboard: Bool { state == .showingKeyboard } // NOLF

	private var state: OverlayState = .normal {
		didSet { updateMenuStrip() }
	}

	// NOLF: the game's view, which the keyboard state moves up
	private let gameView: UIView

	// NOLF: whether the gamepad comes back when the game does. Swiping it away
	// in play turns this off, swiping it in turns it on.
	private var wantsGamepad = true

	/// Where the overlay goes when nothing special is on
	private var restingState: OverlayState {
		inputInteractionModel.isRelativeMouseModeEnabled && wantsGamepad ? .showingGamepad : .normal
	}

	var didBeginThreeFingerGesture: (() -> Void)?
	var didEndKeyboardInput: (() -> Void)?

	init(gameView: UIView) {
		self.gameView = gameView
		super.init(nibName: nil, bundle: nil)
	}

	required init?(coder: NSCoder) { fatalError() }

	// NOLF: what a menu needs that a touch cannot do
	private lazy var skipButton = makeMenuStripButton(symbol: "forward.end", label: "Skip") { [weak self] isDown in
		self?.inputInteractionModel.handle(SDLKey.space, isDown: isDown, hapticFeedback: .key)
	}

	private lazy var keyboardButton = makeMenuStripButton(symbol: "keyboard", label: "Keyboard") { [weak self] isDown in
		guard !isDown else { return }
		self?.transition(to: .showingKeyboard)
	}

	private lazy var preferencesButton = makeMenuStripButton(symbol: "gearshape", label: "Settings") { [weak self] isDown in
		guard !isDown else { return }
		self?.presentPreferences()
	}

	private lazy var menuStrip: UIStackView = {
		let stackView = UIStackView(arrangedSubviews: [
			makeMenuStripButton(symbol: "escape", label: "Back") { [weak self] isDown in
				self?.inputInteractionModel.handle(SDLKey.escape, isDown: isDown, hapticFeedback: .key)
			},
			skipButton,
			keyboardButton,
			preferencesButton
		])
		stackView.translatesAutoresizingMaskIntoConstraints = false
		stackView.axis = .vertical
		stackView.spacing = 8
		return stackView
	}()

	private func makeMenuStripButton(symbol: String, label: String, action: @escaping (Bool) -> Void) -> GamepadButton {
		let button = GamepadButton(
			label: .symbol(symbol),
			buttonSize: .small,
			inputInteractionModel: nil,
			isEditing: false,
			pushKey: { action(true) },
			releaseKey: { action(false) },
			didRequestAssignment: {}
		)
		button.accessibilityLabel = label
		return button
	}

	private func updateMenuStrip() {
		let isShown = state == .normal && !inputInteractionModel.isRelativeMouseModeEnabled
		let isCinematic = inputInteractionModel.gameView == .cinematic
		skipButton.isHidden = !isCinematic
		keyboardButton.isHidden = isCinematic
		preferencesButton.isHidden = isCinematic
		menuStrip.isUserInteractionEnabled = isShown
		UIView.animate(withDuration: 0.2) {
			self.menuStrip.alpha = isShown ? 1 : 0
		}
	}

	private lazy var gestureInputView: GestureInputView = {
		let view = GestureInputView(state: state)
		view.translatesAutoresizingMaskIntoConstraints = false
		return view
	}()

	private lazy var dragInteractionModel: DragInteractionModel = {
		.init(
			fetchState: { [weak self] in
				self?.state ?? .normal
			}, fetchFrameSize: { [weak self] in
				self?.view.bounds.size ?? .zero
			}, transformMainGamepadLayoutView: { [weak self] transform in
				self?.transformMainGamepadLayoutView(transform)
			}, transformAllGamepadLayoutViews: { [weak self] transform in
				self?.transformAllGamepadLayoutViews(transform)
			}, transformSDLView: { [weak self] transform in
				self?.transformSDLContainerView(transform)
			}
		)
	}()

	/// Hide the on-screen gamepad on any Mac (Designed-for-iPad or Catalyst).
	private static let hideGamepad: Bool = UIDevice.deviceType == .mac

	// Recreated by rebuildGamepadLayerViews() when the screen size changes (e.g. iPhone Duo fold),
	// since GamepadLayerView computes its layout from the screen size and safe area at init.
	private lazy var gamepadLayerView: GamepadLayerView = makeGamepadLayerView()
	private lazy var previousGamepadLayerView: GamepadLayerView = makeSecondaryGamepadLayerView()
	private lazy var nextGamepadLayerView: GamepadLayerView = makeSecondaryGamepadLayerView()

	private func makeGamepadLayerView() -> GamepadLayerView {
		let view = GamepadLayerView(
			inputInteractionModel: inputInteractionModel,
			didRequestAssignmentForButton: { [weak self] position in
				self?.presentGamepadButtonAssignment(for: position)
			},
			didRequestAssignmentForSideButton: { [weak self] position in
				self?.presentGamepadSideButtonAssignment(for: position)
			},
			didRequestLayoutSettings: { [weak self] in
				self?.presentLayoutSettings()
			}
		)
		view.isUserInteractionEnabled = (state == .showingGamepad || state == .editingGamepad)
		view.alpha = 0
		view.isHidden = Self.hideGamepad
		return view
	}

	private func makeSecondaryGamepadLayerView() -> GamepadLayerView {
		let view = GamepadLayerView()
		view.isHidden = Self.hideGamepad
		return view
	}

	private lazy var hiddenInputField: HiddenInputField = { [weak self] in
		guard let self else { fatalError() }
		return HiddenInputField(
			inputInteractionModel: inputInteractionModel,
			didTapPreferencesButton: { [weak self] in
				self?.presentPreferences()
			},
			didTapDismissKeyboardButton: { [weak self] in
				guard let self else { return }
				transition(to: restingState)
			},
			hiddenInputFieldDelegate: hiddenInputFieldDelegate
		)
	}()

	private let hiddenInputFieldDelegate = HiddenInputFieldDelegate()

	private lazy var informationView: InformationView = {
		let view = InformationView.withoutConstraints()
		view.isHidden = true
		view.alpha = 0
		return view
	}()

	private let inputInteractionModel = InputInteractionModel.shared

	private var anyCancellables = Set<AnyCancellable>()

	private var gamepadConfig = GamepadManager.shared.config
	private var upcomingGamepadConfig: GamepadConfig?
	private var gamepadSettingsName: String {
		upcomingGamepadConfig?.name ?? gamepadConfig.name
	}

	private var laidOutSize: CGSize = .zero
	private var informationPositionConstraint: NSLayoutConstraint?

	override func viewDidLoad() {
		super.viewDidLoad()

		setupViews()

		hiddenInputFieldDelegate.didInputSDLKey = { [weak self] output in
			self?.inputInteractionModel.handle(output)
		}

		hiddenInputFieldDelegate.willEndEditing = { [weak self] in
			self?.handleWillEndHiddenInputEditing()
		}

		setupGestureInputView()

		if state != .normal {
			transition(to: state)
		}

		loadGamepadSettings()

		listenToChanges()
		updateMenuStrip()
	}

	override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)

		if !Self.hideGamepad {
			if state == .normal || state == .showingKeyboard {
				gamepadLayerView.transform = .init(translationX: 0, y: -view.bounds.size.height)
			}
		}

		if !Self.hideGamepad, gamepadLayerView.alpha == 0 {
			UIView.animate(withDuration: 0.2, delay: 0.5) {
				self.gamepadLayerView.alpha = 1
			}
		}
	}

	private func setupViews() {
		view.addSubview(gestureInputView)
		gestureInputView.addSubview(hiddenInputField)
		addGamepadLayerViews()

		view.addSubview(informationView)

		view.addSubview(menuStrip)

		let informationPosition = informationView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
		informationPositionConstraint = informationPosition
		NSLayoutConstraint.activate([
			gestureInputView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			gestureInputView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			gestureInputView.topAnchor.constraint(equalTo: view.topAnchor),
			gestureInputView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

			hiddenInputField.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			hiddenInputField.bottomAnchor.constraint(equalTo: view.topAnchor, constant: -3000),

			informationView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			informationPosition,
			informationView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 8),
			informationView.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -8),

			menuStrip.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
			menuStrip.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8)
		])
	}

	private func addGamepadLayerViews() {
		gestureInputView.insertSubview(gamepadLayerView, belowSubview: hiddenInputField)
		gestureInputView.insertSubview(previousGamepadLayerView, belowSubview: hiddenInputField)
		gestureInputView.insertSubview(nextGamepadLayerView, belowSubview: hiddenInputField)

		NSLayoutConstraint.activate([
			gamepadLayerView.leadingAnchor.constraint(equalTo: gestureInputView.leadingAnchor),
			gamepadLayerView.trailingAnchor.constraint(equalTo: gestureInputView.trailingAnchor),
			gamepadLayerView.topAnchor.constraint(equalTo: gestureInputView.topAnchor),
			gamepadLayerView.bottomAnchor.constraint(equalTo: gestureInputView.bottomAnchor),

			previousGamepadLayerView.widthAnchor.constraint(equalTo: gamepadLayerView.widthAnchor),
			previousGamepadLayerView.heightAnchor.constraint(equalTo: gamepadLayerView.heightAnchor),
			previousGamepadLayerView.centerYAnchor.constraint(equalTo: gamepadLayerView.centerYAnchor),
			previousGamepadLayerView.trailingAnchor.constraint(equalTo: gamepadLayerView.leadingAnchor),

			nextGamepadLayerView.widthAnchor.constraint(equalTo: gamepadLayerView.widthAnchor),
			nextGamepadLayerView.heightAnchor.constraint(equalTo: gamepadLayerView.heightAnchor),
			nextGamepadLayerView.centerYAnchor.constraint(equalTo: gamepadLayerView.centerYAnchor),
			nextGamepadLayerView.leadingAnchor.constraint(equalTo: gamepadLayerView.trailingAnchor),
		])
	}

	// Needed for adapting offsets when an iPhone Duo folds/unfolds
	private func rebuildGamepadLayerViews() {
		let alpha = gamepadLayerView.alpha
		let transform = gamepadLayerView.transform

		gamepadLayerView.removeFromSuperview()
		previousGamepadLayerView.removeFromSuperview()
		nextGamepadLayerView.removeFromSuperview()

		gamepadLayerView = makeGamepadLayerView()
		previousGamepadLayerView = makeSecondaryGamepadLayerView()
		nextGamepadLayerView = makeSecondaryGamepadLayerView()
		addGamepadLayerViews()
		loadGamepadSettings()

		gamepadLayerView.alpha = alpha
		gamepadLayerView.set(isEditing: state == .editingGamepad)
		transformAllGamepadLayoutViews(transform)
	}

	override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
		super.viewWillTransition(to: size, with: coordinator)

		updateFleetingSideButtonAnchorsIfEligible(to: size, with: coordinator)
	}

	private func updateFleetingSideButtonAnchorsIfEligible(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
		guard !Self.hideGamepad,
			  size == view.bounds.size,
			  GamepadSideButtonLayout.isAvailable else {
			return
		}

		coordinator.animate(alongsideTransition: { [weak self] _ in
			self?.updateFleetingSideButtonAnchors()
		}, completion: { [weak self] _ in
			// In case the scene orientation wasn't updated yet during the animation
			self?.updateFleetingSideButtonAnchors()
		})
	}

	private func updateFleetingSideButtonAnchors() {
		for gamepadLayerView in [gamepadLayerView, previousGamepadLayerView, nextGamepadLayerView] {
			if gamepadLayerView.updateFleetingSideButtonAnchor() {
				gamepadLayerView.layoutIfNeeded()
			}
		}
	}

	private func listenToChanges() {
		inputInteractionModel.changeSubject.sink{ [weak self] change in
			if case .viewChanged = change {
				self?.handleViewChanged()
			}
		}.store(in: &anyCancellables)
		LocalNotification.observe(.enteredKeyboardModeWhileUsingHardwareKeyboard, self, #selector(handleEnteredKeyboardModeWhileUsingHardwareKeyboard))
		LocalNotification.observe(.layoutsReset, self, #selector(handleLayoutsReset))
		LocalNotification.observe(.layoutEditingRequested, self, #selector(beginLayoutEditing))
		NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChangePosition), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidChangePosition), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
	}

	// NOLF: the gamepad comes with play and goes with a menu. An edit in progress
	// is left alone, it ends in the resting state.
	private func handleViewChanged() {
		updateMenuStrip()
		guard state != .editingGamepad, !gestureInputView.isDragging else {
			return
		}
		moveToRestingState()
		if state == .showingGamepad, !hasShownPlayHint {
			hasShownPlayHint = true
			informationView.showInformation(
				for: .showingGamepad,
				gamepadSettingsName: gamepadSettingsName,
				showHints: MiscellaneousSettings.current.showHints
			)
		}
	}

	private var hasShownPlayHint = false

	private func moveToRestingState() {
		let restingState = restingState
		guard state != restingState else {
			return
		}
		UIView.animate(withDuration: 0.25) {
			self.transition(to: restingState)
		}
	}

	// NOLF: a way in and out of editing without the three-finger swipe
	@objc
	private func beginLayoutEditing() {
		UIView.animate(withDuration: 0.25) {
			self.transition(to: .editingGamepad)
		}
		informationView.show(hint: "Tap a slot to change it, the gear when done", atBottom: true)
	}

	private func endLayoutEditing() {
		if gamepadConfig.updateSlotPositionsIfNeeded() {
			gamepadLayerView.load(config: gamepadConfig)
		}
		gamepadLayerView.set(isEditing: false)
		moveToRestingState()
	}

	private func editLayout(_ config: GamepadConfig) {
		config.saveAsCurrent()
		gamepadConfig = config
		loadGamepadSettings()
		informationView.show(title: config.name, atBottom: false)
	}

	@objc
	private func handleLayoutsReset() {
		gamepadConfig = GamepadManager.shared.config
		upcomingGamepadConfig = nil
		loadGamepadSettings()
	}

	private func loadGamepadSettings() {
		guard !Self.hideGamepad else { return }
		gamepadLayerView.load(config: gamepadConfig)
		previousGamepadLayerView.load(config: GamepadManager.shared.previousConfig)
		nextGamepadLayerView.load(config: GamepadManager.shared.nextConfig)
	}

	private func transition(
		to state: OverlayState,
		allowHiddenInputFieldResponserResignation: Bool = true
	) {
		// On Mac, only the normal and keyboard states are allowed.
		if Self.hideGamepad && (state == .showingGamepad || state == .editingGamepad) {
			return
		}

		self.state = state
		switch state {
		case .normal:
			gamepadLayerView.alpha = 1
			transformSDLContainerView(.identity)
			dragInteractionModel.resetSdlViewVerticalOffset()
			if allowHiddenInputFieldResponserResignation {
				hiddenInputField.resignFirstResponder()
			}
			transformAllGamepadLayoutViews(.init(translationX: 0, y: -view.bounds.size.height))
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = false
		case .showingGamepad:
			// NOLF: play can begin while the keyboard is up (naming a saved game).
			if hiddenInputField.isFirstResponder {
				transformSDLContainerView(.identity)
				dragInteractionModel.resetSdlViewVerticalOffset()
				hiddenInputField.resignFirstResponder()
			}
			transformAllGamepadLayoutViews(.identity)
			gamepadLayerView.set(isEditing: false)
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = true
		case .showingKeyboard:
			_ = hiddenInputField.becomeFirstResponder()
			transformAllGamepadLayoutViews(.init(translationX: 0, y: -view.bounds.size.height))
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = false
		case .editingGamepad:
			transformAllGamepadLayoutViews(.identity)
			gamepadLayerView.set(isEditing: true)
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = true
		}
	}

	private func transitionToUpcomingGamepadConfig() {
		guard let upcomingGamepadConfig else {
			return
		}
		upcomingGamepadConfig.saveAsCurrent()
		gamepadConfig = upcomingGamepadConfig
		self.upcomingGamepadConfig = nil
		loadGamepadSettings()
		transition(to: .showingGamepad)
	}

	private func setupGestureInputView() {
		gestureInputView.reportThreeFingerDragProgress = { [weak self] delta in
			self?.dragInteractionModel.handleThreeFingerDragProgress(delta)
		}

		gestureInputView.didBeginThreeFingerGesture = { [weak self] in
			guard let self else { return }
			didBeginThreeFingerGesture?()
			if MiscellaneousSettings.current.gestureHapticFeedback {
				UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
			}

			gamepadLayerView.layer.removeAllAnimations()
			previousGamepadLayerView.layer.removeAllAnimations()
			nextGamepadLayerView.layer.removeAllAnimations()
		}

		gestureInputView.didReleaseThreeFingerGesture = { [weak self] in
			guard let self else { return }

			let result = dragInteractionModel.handleReleaseThreeFingerGesture()

			if result.state == .showingGamepad {
				wantsGamepad = true
			} else if result.state == .normal, state == .showingGamepad, inputInteractionModel.isRelativeMouseModeEnabled {
				wantsGamepad = false
			}

			switch result.gamepadChange {
			case .next:
				upcomingGamepadConfig = GamepadManager.shared.nextConfig
			case .previous:
				upcomingGamepadConfig = GamepadManager.shared.previousConfig
			default: break
			}

			informationView.showInformation(
				for: result.state,
				gamepadSettingsName: gamepadSettingsName,
				showHints: Self.hideGamepad ? false : MiscellaneousSettings.current.showHints
			)

			if result.state == .showingKeyboard {
				gamepadLayerView.alpha = 0
			}

			UIView.animate(
				withDuration: result.willTranslateInLongAxis ? 0.6 : 0.28,
				delay: 0.0,
				usingSpringWithDamping: 0.6,
				initialSpringVelocity: 1.5,
				animations: {
					switch result.gamepadChange {
					case .none:
						self.transition(to: result.state)
					case .next:
						self.transformAllGamepadLayoutViews(.init(translationX: -self.view.bounds.size.width, y: 0))
					case .previous:
						self.transformAllGamepadLayoutViews(.init(translationX: self.view.bounds.size.width, y: 0))
					}
				},
				completion: { [weak self] _ in
					guard let self else { return }
					transitionToUpcomingGamepadConfig()
					if gamepadConfig.updateSlotPositionsIfNeeded() {
						gamepadLayerView.load(config: gamepadConfig)
					}
				}
			)
		}

		gestureInputView.reportTwoFingerDragProgress = { [weak self] delta in
			self?.dragInteractionModel.handleTwoFingerDragProgress(delta)
		}

	}

	private func transformMainGamepadLayoutView(_ transform: CGAffineTransform) {
		gamepadLayerView.transform = transform
	}

	private func transformAllGamepadLayoutViews(_ transform: CGAffineTransform) {
		gamepadLayerView.transform = transform
		previousGamepadLayerView.transform = transform
		nextGamepadLayerView.transform = transform
	}

	private func transformSDLContainerView(_ transform: CGAffineTransform) {
		gameView.transform = transform
	}

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		informationPositionConstraint?.constant = -view.bounds.height / 4
		guard laidOutSize != view.bounds.size else { return }
		if laidOutSize != .zero, !Self.hideGamepad {
			rebuildGamepadLayerViews()
		}
		laidOutSize = view.bounds.size
		if state == .normal || state == .showingKeyboard {
			transformAllGamepadLayoutViews(.init(translationX: 0, y: -view.bounds.height))
		}
	}

	@objc
	private func presentPreferences() {
		guard presentedViewController == nil else { return }
		transition(to: restingState)
		present(UIHostingController(rootView: SettingsView()), animated: true)
	}

	private func presentGamepadButtonAssignment(for position: GamepadButtonPosition) {
		guard !gestureInputView.isDragging else {
			return
		}

		let vc = GamepadAssignButtonViewController(
			for: .regular,
			editing: gamepadConfig.getAssignment(for: position)
		){ [weak self] vc, result in
			guard let self else { return }

			vc.removeFromParent()
			vc.view.removeFromSuperview()

			switch result {
			case .assignment(let assignment):
				switch assignment {
				case .specialButton(let specialButton):
					gamepadConfig.replace(with: specialButton, at: position)
				case .key(let key):
					gamepadConfig.replace(with: key, at: position)
				case .joystick(let joystickType):
					do {
						try gamepadConfig.replace(with: joystickType, at: position)
					} catch GamepadConfigError.joystickAtBottomRow {
						let alertVc = UIAlertController.withMessage("Regular size joystick must be placed above bottom row")
						present(alertVc, animated: true)
					} catch GamepadConfigError.joystickAtRightEdge {
						let alertVc = UIAlertController.withMessage("Regular size joystick must be placed at least one column left of rightmost column")
						present(alertVc, animated: true)
					} catch GamepadConfigError.joystickHasNoLayoutSpace {
						let alertVc = UIAlertController.withMessage("The slot to the right, below and diagnoally right and below must all be vacant for a joystick to be placed. A regular sized joystick needs 2x2 slots.")
						present(alertVc, animated: true)
					} catch {}
				case .selectionWheelButton(let selectionWheelButtonConfig):
					gamepadConfig.replace(with: selectionWheelButtonConfig, at: position)
				case .gamepadScrollTrackpad:
					gamepadConfig.replaceWithScrollTrackpad(at: position)
				}
			case .unassign:
				gamepadConfig.removeAssignment(at: position)
			default:
				break
			}

			gamepadLayerView.load(config: gamepadConfig)
		}

		embed(vc)
		vc.animatePresent()
	}

	private func presentGamepadSideButtonAssignment(for position: GamepadSideButtonPosition) {
		guard !gestureInputView.isDragging else {
			return
		}

		let vc = GamepadAssignButtonViewController(
			for: .small,
			editing: gamepadConfig.getAssignment(for: position)
		) { [weak self] vc, result in
			guard let self else { return }

			vc.removeFromParent()
			vc.view.removeFromSuperview()

			switch result {
			case .assignment(let assignment):
				switch assignment {
				case .specialButton(let specialButton):
					gamepadConfig.replace(with: specialButton, at: position)
				case .key(let key):
					gamepadConfig.replace(with: key, at: position)
				case .joystick,
						.selectionWheelButton:
					fatalError()
				case .gamepadScrollTrackpad:
					gamepadConfig.replaceWithScrollTrackpad(at: position)
				}
			case .unassign:
				gamepadConfig.removeAssignment(at: position)
			default:
				break
			}

			gamepadLayerView.load(config: gamepadConfig)

			view.layoutIfNeeded()

			UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseInOut]) {
				self.gamepadLayerView.updateSlotVisiblity(afterUpdating: position)
			}
		}

		embed(vc)
		vc.animatePresent()
	}

	private func presentLayoutSettings() {
		guard !gestureInputView.isDragging else {
			return
		}

		let menu = UIAlertController(title: gamepadSettingsName, message: nil, preferredStyle: .alert)
		menu.addAction(.init(title: "Done", style: .default) { [weak self] _ in self?.endLayoutEditing() })
		menu.addAction(.init(title: "Next layout", style: .default) { [weak self] _ in self?.editLayout(GamepadManager.shared.nextConfig) })
		menu.addAction(.init(title: "Previous layout", style: .default) { [weak self] _ in self?.editLayout(GamepadManager.shared.previousConfig) })
		menu.addAction(.init(title: "Rename…", style: .default) { [weak self] _ in self?.presentRenaming() })
		menu.addAction(.init(title: "Cancel", style: .cancel))
		menu.preferredAction = menu.actions.first
		present(menu, animated: true)
	}

	private func presentRenaming() {
		let alertVC = UIAlertController(title: "Name layout", message: nil, preferredStyle: .alert)
		alertVC.addTextField() { textField in
			textField.autocapitalizationType = .words
		}
		alertVC.addAction(.init(title: "Cancel", style: .cancel))
		alertVC.addAction(.init(title: "OK", style: .default, handler: { [weak self] _ in
			guard let self,
				  let text = alertVC.textFields?[0].text,
			!text.isEmpty else {
				return
			}

			gamepadConfig.set(name: text)

			gamepadLayerView.load(config: gamepadConfig)
		}))

		present(alertVC, animated: true)
	}


	private func handleWillEndHiddenInputEditing() {
		if UIDevice.isIPhoneDuo && state == .showingKeyboard {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
				guard let self,
					  state == .showingKeyboard,
					  !hiddenInputField.isFirstResponder else {
					return
				}
				if hiddenInputField.hasMovedToAnotherScreen {
					hiddenInputField.reacquireKeyboard()
				} else {
					transition(to: restingState, allowHiddenInputFieldResponserResignation: false)
					didEndKeyboardInput?()
				}
			}
		} else { // Not iPhone Duo showing keyboard
			transition(to: restingState, allowHiddenInputFieldResponserResignation: false)
			DispatchQueue.main.async { [weak self] in
				self?.didEndKeyboardInput?()
			}
		}
	}

	@objc
	private func handleEnteredKeyboardModeWhileUsingHardwareKeyboard() {
		transition(to: restingState)

		informationView.show(
			hint: "Keyboard mode not available while using hardware keyboard",
			atBottom: true
		)
	}

	@objc
	private func keyboardWillChangePosition(notification: NSNotification) {
		if let keyboardFrame: NSValue = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue {
			hiddenInputField.reportKeyboardWillChangePosition(keyboardFrame.cgRectValue)
		}
	}

	@objc
	private func keyboardDidChangePosition(notification: NSNotification) {
		if let keyboardFrame: NSValue = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue {
			hiddenInputField.reportKeyboardDidChangePosition(keyboardFrame.cgRectValue)
		}
	}
}
