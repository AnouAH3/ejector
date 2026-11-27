import AppKit
import EjectorCore

final class BlockerRowView: NSView {
    private let onKill: () -> Void
    private let killButton: NSButton

    init(blocker: Blocker, onKill: @escaping () -> Void) {
        self.onKill = onKill
        self.killButton = NSButton(
            title: blocker.isRoot
                ? L10n.t("结束（需授权）", "Quit (needs admin)")
                : L10n.t("结束进程", "Quit process"),
            target: nil,
            action: nil
        )
        super.init(frame: .zero)

        wantsLayer = true

        var badges: [String] = []
        if blocker.isRoot { badges.append("root") }
        if blocker.hasWriteAccess { badges.append(L10n.t("写入中", "writing")) }
        if blocker.isKnownSystemDaemon { badges.append(L10n.t("系统服务", "system service")) }
        if blocker.kind == .workingDirectory { badges.append(L10n.t("工作目录", "working dir")) }

        let title = "\(blocker.name)   PID \(blocker.pid) · \(blocker.user)"
        let nameLabel = NSTextField(labelWithString: title)
        nameLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let reasonText = badges.isEmpty ? blocker.reason : blocker.reason + "  [" + badges.joined(separator: " · ") + "]"
        let reasonLabel = NSTextField(labelWithString: reasonText)
        reasonLabel.font = .systemFont(ofSize: 11)
        reasonLabel.textColor = .secondaryLabelColor
        reasonLabel.lineBreakMode = .byTruncatingTail
        reasonLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let pathLabel = NSTextField(labelWithString: blocker.openPaths.first ?? blocker.executablePath)
        pathLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        pathLabel.textColor = .tertiaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textStack = NSStackView(views: [nameLabel, reasonLabel, pathLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)

        killButton.target = self
        killButton.action = #selector(handleKill)
        killButton.bezelStyle = .rounded
        killButton.controlSize = .small
        killButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(textStack)
        addSubview(killButton)

        NSLayoutConstraint.activate([
            textStack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            textStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            textStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: killButton.leadingAnchor, constant: -8),

            killButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            killButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setEnabled(_ enabled: Bool) {
        killButton.isEnabled = enabled
    }

    @objc private func handleKill() {
        onKill()
    }
}
