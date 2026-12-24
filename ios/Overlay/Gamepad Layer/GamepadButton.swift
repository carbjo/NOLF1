//
//  Gamepad.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-26.
//

import UIKit
import Combine

class GamepadButton: UIButton {
	enum Label {
		case text(String)
		case icon(ImageResource)
		case thinIcon(ImageResource)
		case twoIcons(ImageResource, ImageResource)
		case symbol(String) // NOLF: an SF Symbol
	}

	private lazy var iconStackView: UIStackView = {
		let stackView = UIStackView.withoutConstraints()
		stackView.axis = .horizontal
		stackView.isUserInteractionEnabled = false
		return stackView
	}()

	private let specialButtonConfig: SpecialButton?
	private let didPush: (() -> Void)
	private let didRelease: (() -> Void)
	private let didRequestAssignment: (() -> Void)

	private weak var inputInteractionModel: InputInteractionModel?

	private var isEditing: Bool = false
	private var isToggledOn: Bool = false

	private var anyCancellables = Set<AnyCancellable>()

	init(
		label: Label,
		buttonSize: GamepadButtonSize,
		specialButtonConfig: SpecialButton? = nil,
		inputInteractionModel: InputInteractionModel?,
		isEditing: Bool,
		pushKey: @escaping (() -> Void),
		releaseKey: @escaping (() -> Void),
		didRequestAssignment: @escaping (() -> Void)
	) {
		self.specialButtonConfig = specialButtonConfig
		self.didPush = pushKey
		self.didRelease = releaseKey
		self.didRequestAssignment = didRequestAssignment
		self.inputInteractionModel = inputInteractionModel

		super.init(frame: .zero)

		configuration = .defaultConfig

		if buttonSize == .small {
			configuration!.contentInsets = .init(top: 0, leading: 2, bottom: 0, trailing: 2)
			configuration!.titleTextAttributesTransformer =
			   UIConfigurationTextAttributesTransformer { incoming in
				 var outgoing = incoming
				 outgoing.font = .systemFont(ofSize: 13)
				 return outgoing
			 }
		}

		switch label {
		case .text(let text):
			setTitle(text, for: .normal)
		case .icon(let icon):
			setImage(.init(resource: icon), for: .normal)
		case .thinIcon(let icon):
			setImage(.init(resource: icon).withUltraLightConfiguration(), for: .normal)
		case .symbol(let name):
			setImage(UIImage(systemName: name), for: .normal)
			configuration!.preferredSymbolConfigurationForImage = .init(pointSize: buttonSize == .small ? 15 : 22, weight: .regular)
			configuration!.contentInsets = .zero
			accessibilityLabel = specialButtonConfig?.label
		case .twoIcons(let icon1, let icon2):
			iconStackView.addArrangedSubview(createImageView(forIcon: icon1))
			iconStackView.addArrangedSubview(createImageView(forIcon: icon2))
			addSubview(iconStackView)

			NSLayoutConstraint.activate([
				iconStackView.centerXAnchor.constraint(equalTo: centerXAnchor),
				iconStackView.centerYAnchor.constraint(equalTo: centerYAnchor)
			])
		}

		titleLabel?.textAlignment = .center

		let length = buttonSize.length

		NSLayoutConstraint.activate([
			widthAnchor.constraint(equalToConstant: length),
			heightAnchor.constraint(equalToConstant: length)
		])

		addTarget(self, action: #selector(keyDown), for: .touchDown)
		addTarget(self, action: #selector(keyUp), for: .touchUpInside)
		addTarget(self, action: #selector(keyUp), for: .touchUpOutside)
		addTarget(self, action: #selector(keyUp), for: .touchCancel) // NOLF: or a call leaves the key down

		addTarget(self, action: #selector(didTap), for: .touchUpInside)

		set(isEditing: isEditing)

		if let inputInteractionModel {
			listenToChanges(from: inputInteractionModel)

			if let specialButtonConfig {
				isToggledOn = inputInteractionModel.isLatched(specialButtonConfig)
				updateColor()
			}
		}
	}
	
	required init?(coder: NSCoder) { fatalError() }

	private func listenToChanges(from inputInteractionModel: InputInteractionModel) {
		inputInteractionModel.changeSubject.sink{ [weak self] change in
			guard let self else { return }
			switch change {
			case .latchChanged(let button, let isOn) where button == specialButtonConfig:
				isToggledOn = isOn
				updateColor()
			default: break
			}
		}.store(in: &anyCancellables)
	}

	func set(isEditing: Bool) {
		self.isEditing = isEditing
		updateColor()
	}

	// NOLF: a finger holding down Fire goes on aiming
	override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
		if !isEditing, specialButtonConfig?.steers == true {
			let point = touch.preciseLocation(in: nil)
			let previousPoint = touch.precisePreviousLocation(in: nil)
			inputInteractionModel?.handleLook(.init(dx: point.x - previousPoint.x, dy: point.y - previousPoint.y))
		}
		return super.continueTracking(touch, with: event)
	}

	override func point(inside point: CGPoint, with _: UIEvent?) -> Bool {
		bounds.insetBy(dx: -2, dy: -4).contains(point)
	}

	private func updateColor() {
		if isEditing {
			configuration?.baseBackgroundColor = .lightGray.withAlphaComponent(0.85)
			return
		}
		if isToggledOn {
			configuration?.baseBackgroundColor = .orange.withAlphaComponent(0.6) // NOLF: was a gray hard to tell apart
		} else {
			configuration?.baseBackgroundColor = .lightGray.withAlphaComponent(0.5)
		}
	}

	private func createImageView(forIcon icon: ImageResource) -> UIImageView {
		let imageView = UIImageView(image: .init(resource: icon))
		imageView.tintColor = .white
		return imageView
	}

	@objc private func keyDown() {
		guard !isEditing else { return }

		didPush()
	}

	@objc private func keyUp() {
		guard !isEditing else { return }
		
		didRelease()
	}

	@objc private func didTap() {
		if isEditing {
			didRequestAssignment()
		}
	}
}

extension SpecialButton {
	var gamepadLabel: GamepadButton.Label { .symbol(symbolName) }
}
