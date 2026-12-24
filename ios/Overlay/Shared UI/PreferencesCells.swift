//
//  PreferencesCells.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-11-30.
//

import UIKit

class PreferencesRadioButtonChoiceCell: UITableViewCell {
	enum MarginSize {
		case regular
		case small
	}

	private lazy var checkboxImageView: UIImageView = {
		let view = UIImageView.withoutConstraints()
		NSLayoutConstraint.activate([
			view.widthAnchor.constraint(equalToConstant: 22),
			view.heightAnchor.constraint(equalToConstant: 22)
		])
		view.tintColor = Colors.secondaryText
		return view
	}()

	private lazy var titleLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.numberOfLines = 0
		label.lineBreakMode = .byWordWrapping
		label.font = .systemFont(ofSize: 14)
		label.textColor = Colors.primaryText
		return label
	}()

	init(
		title: String,
		isSelected: Bool,
		marginSize: MarginSize = .regular
	) {
		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = .clear

		titleLabel.text = title

		contentView.addSubview(checkboxImageView)
		contentView.addSubview(titleLabel)

		let margin: CGFloat = marginSize == .regular ? 16 : 8

		NSLayoutConstraint.activate([
			checkboxImageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			checkboxImageView.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

			titleLabel.leadingAnchor.constraint(equalTo: checkboxImageView.trailingAnchor, constant: 8),
			titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: margin),
			titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
			titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -margin)
		])

		configure(isSelected: isSelected)
	}

	required init?(coder: NSCoder) { fatalError() }

	func configure(isSelected: Bool) {
		checkboxImageView.image = UIImage(resource: isSelected ? .checkmarkCircleFill : .circle)
	}
}

class PreferencesEditableSectionHeaderCell: UITableViewHeaderFooterView {
	private lazy var titleLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.font = .systemFont(ofSize: 15, weight: .semibold)
		label.textColor = Colors.sectionHeaderText
		label.numberOfLines = 0
		label.lineBreakMode = .byWordWrapping
		return label
	}()

	private lazy var editButton: UIButton = {
		let button = UIButton(type: .system)
		button.translatesAutoresizingMaskIntoConstraints = false
		button.tintColor = Colors.primaryText
		button.titleLabel?.font = .boldSystemFont(ofSize: 15)
		button.addTarget(self, action: #selector(editButtonPushed), for: .touchUpInside)
		return button
	}()

	private let didTapEditButton: (() -> Void)
	private var isEditing: Bool

	init(
		title: String,
		shouldShowEdit: Bool,
		isEditing: Bool = false,
		didTapEditButton: @escaping (() -> Void)
	) {
		self.isEditing = isEditing
		self.didTapEditButton = didTapEditButton

		super.init(reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground

		titleLabel.text = title

		editButton.setContentHuggingPriority(.required, for: .horizontal)
		editButton.setContentHuggingPriority(.required, for: .vertical)

		contentView.addSubview(titleLabel)
		contentView.addSubview(editButton)

		NSLayoutConstraint.activate([
			titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
			titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8).withPriority(.required - 1),

			editButton.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 16),
			editButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
			editButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
			editButton.heightAnchor.constraint(equalToConstant: 44)
		])

		config(shouldShowEdit: shouldShowEdit)
		updateEditButtonTitle()
	}

	required init?(coder: NSCoder) { fatalError() }

	func config(shouldShowEdit: Bool) {
		editButton.isHidden = !shouldShowEdit
	}

	private func updateEditButtonTitle() {
		editButton.setTitle(isEditing ? "Done" : "Edit", for: .normal)
	}

	@objc private func editButtonPushed() {
		isEditing = !isEditing
		updateEditButtonTitle()
		didTapEditButton()
	}
}
