//
//  HiddenInputFieldKeyboardAccessoryView.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-19.
//

import UIKit

class HiddenInputFieldKeyboardAccessoryView: UIView {
	private lazy var leftStackView: UIStackView = {
		let stackView = UIStackView.withoutConstraints()
		stackView.axis = .horizontal
		stackView.distribution = .fill
		return stackView
	}()

	private lazy var escButton: UIButton = {
		createButton(title: "esc")
	}()

	private lazy var tabButton: UIButton = {
		createButton(title: "tab")
	}()

	private lazy var upButton: UIButton = {
		createButton(title: "↑")
	}()

	private lazy var downButton: UIButton = {
		createButton(title: "↓")
	}()

	private lazy var preferencesButton: UIButton = {
		let button = UIButton.withoutConstraints()
		button.setImage(ImageResource.gearshape.asSymbolImage(),
			for: .normal
		)
		button.configuration = buttonConfig()
		button.layer.cornerRadius = 8
		button.addTarget(self, action: #selector(preferencesButtonPushed), for: .touchUpInside)
		return button
	}()

	private lazy var rightStackView: UIStackView = {
		let stackView = UIStackView.withoutConstraints()
		stackView.axis = .horizontal
		return stackView
	}()

	private lazy var dismissKeyboardButton: UIButton = {
		let button = UIButton.withoutConstraints()
		button.setImage(ImageResource.keyboardChevronCompactDown.asSymbolImage(),
			for: .normal
		)
		button.configuration = buttonConfig()
		button.layer.cornerRadius = 8
		button.addTarget(self, action: #selector(dismissKeyboardButtonPushed), for: .touchUpInside)
		return button
	}()


	private let inputInteractionModel: InputInteractionModel
	private let didTapPreferencesButton: (() -> Void)
	private let didTapDismissKeyboardButton: (() -> Void)

	private var pushKey: ((SDLKey) -> Void)!
	private var releaseKey: ((SDLKey) -> Void)!

	private let deviceScreenSize = UIScreen.deviceScreenSize

	init(
		inputInteractionModel: InputInteractionModel,
		didTapPreferencesButton: @escaping (() -> Void),
		didTapDismissKeyboardButton: @escaping (() -> Void)
	) {
		self.inputInteractionModel = inputInteractionModel
		self.didTapPreferencesButton = didTapPreferencesButton
		self.didTapDismissKeyboardButton = didTapDismissKeyboardButton

		super.init(
			frame: .init(
				origin: .zero,
				size: .init(
					width: 100,
					height: 44
				)
			)
		)

		translatesAutoresizingMaskIntoConstraints = false

		addSubview(leftStackView)
		addSubview(rightStackView)

		let spacing: CGFloat
		let sideMargin: CGFloat
		switch (deviceScreenSize, UIScreen.isPortraitMode) {
		case (.normal, _):
			spacing = 8
			sideMargin = 16
		case (.small, false):
			spacing = 4
			sideMargin = 8
			preferencesButton.setTargetWidth(44)
			dismissKeyboardButton.setTargetWidth(44)
		case (.small, true),
			(.tiny, _):
			spacing = 3
			sideMargin = 4
			preferencesButton.setTargetWidth(38)
			dismissKeyboardButton.setTargetWidth(38)
		}

		leftStackView.spacing = spacing
		rightStackView.spacing = spacing

		leftStackView.addArrangedSubview(escButton)
		leftStackView.addArrangedSubview(tabButton)
		leftStackView.addArrangedSubview(upButton)
		leftStackView.addArrangedSubview(downButton)

		rightStackView.addArrangedSubview(preferencesButton)
		if !UIDevice.isIPadIdiom {
			rightStackView.addArrangedSubview(dismissKeyboardButton)
		}

		NSLayoutConstraint.activate([
			leftStackView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: sideMargin),
			leftStackView.topAnchor.constraint(equalTo: topAnchor),
			leftStackView.bottomAnchor.constraint(equalTo: bottomAnchor),

			rightStackView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -sideMargin),
			rightStackView.topAnchor.constraint(equalTo: topAnchor),
			rightStackView.bottomAnchor.constraint(equalTo: bottomAnchor)
		])

		escButton.addTarget(self, action: #selector(escPushed), for: .touchDown)
		tabButton.addTarget(self, action: #selector(tabPushed), for: .touchDown)
		upButton.addTarget(self, action: #selector(upPushed), for: .touchDown)
		downButton.addTarget(self, action: #selector(downPushed), for: .touchDown)

		escButton.addTarget(self, action: #selector(escReleased), for: .touchUpInside)
		tabButton.addTarget(self, action: #selector(tabReleased), for: .touchUpInside)
		upButton.addTarget(self, action: #selector(upReleased), for: .touchUpInside)
		downButton.addTarget(self, action: #selector(downReleased), for: .touchUpInside)
		escButton.addTarget(self, action: #selector(escReleased), for: .touchUpOutside)
		tabButton.addTarget(self, action: #selector(tabReleased), for: .touchUpOutside)
		upButton.addTarget(self, action: #selector(upReleased), for: .touchUpOutside)
		downButton.addTarget(self, action: #selector(downReleased), for: .touchUpOutside)

		pushKey = { [weak self] key in
			self?.inputInteractionModel.handle(key, isDown: true)
		}
		releaseKey = { [weak self] key in
			self?.inputInteractionModel.handle(key, isDown: false)
		}
	}
	
	required init?(coder: NSCoder) { fatalError() }

	@objc private func escPushed() {
		pushKey?(SDLKey.escape)
	}
	
	@objc private func escReleased() {
		releaseKey?(SDLKey.escape)
	}

	@objc private func tabPushed() {
		pushKey?(SDLKey.tab)
	}

	@objc private func tabReleased() {
		releaseKey?(SDLKey.tab)
	}

	@objc private func upPushed() {
		pushKey?(SDLKey.up)
	}

	@objc private func upReleased() {
		releaseKey?(SDLKey.up)
	}

	@objc private func downPushed() {
		pushKey?(SDLKey.down)
	}

	@objc private func downReleased() {
		releaseKey?(SDLKey.down)
	}

	@objc private func preferencesButtonPushed() {
		didTapPreferencesButton()
	}

	@objc private func dismissKeyboardButtonPushed() {
		didTapDismissKeyboardButton()
	}

	private func createButton(title: String) -> UIButton {
		let button = UIButton.withoutConstraints()
		button.setTitle(title, for: .normal)
		button.configuration = buttonConfig()
		button.backgroundColor = .gray
		button.layer.cornerRadius = 8
		return button
	}
}

@MainActor
private func buttonConfig() -> UIButton.Configuration {
	var configuration = UIButton.Configuration.filled()
	configuration.baseForegroundColor = .white
	configuration.baseBackgroundColor = .lightGray
	let margin: CGFloat = UIScreen.deviceScreenSize == .tiny ? 12 : 16
	configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: margin, bottom: 0, trailing: margin)
	configuration.background.cornerRadius = 8
	return configuration
}
