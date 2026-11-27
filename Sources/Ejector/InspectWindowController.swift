import AppKit
import EjectorCore

/// NSStackView 在非翻转坐标系里会被滚动视图底部对齐，导致内容贴底、顶部留白。
private final class FlippedStackView: NSStackView {
    override var isFlipped: Bool { true }
}

final class InspectWindowController: NSWindowController, NSWindowDelegate {
    private(set) var volume: MountedVolume
    private let engine: EjectorEngine
    var onClose: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private let stack = FlippedStackView()
    private let scrollView = NSScrollView()
    private let diagnoseButton = NSButton(title: L10n.t("重新检查", "Check again"), target: nil, action: nil)
    private let killAllButton = NSButton(title: L10n.t("结束全部占用者", "Quit all blockers"), target: nil, action: nil)
    private var renderedBlockers: [Blocker] = []
    private var isBusy = false

    init(volume: MountedVolume, engine: EjectorEngine, autoDiagnose: Bool = true) {
        self.volume = volume
        self.engine = engine

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 440),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Ejector — \(volume.name)"
        window.minSize = NSSize(width: 480, height: 320)
        window.center()
        super.init(window: window)
        window.delegate = self
        buildUI()
        if autoDiagnose {
            runDiagnosis()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    // MARK: - UI

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        let headerStack = NSStackView(views: [titleLabel, statusLabel])
        headerStack.orientation = .vertical
        headerStack.alignment = .leading
        headerStack.spacing = 4
        headerStack.translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.documentView = stack
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        diagnoseButton.target = self
        diagnoseButton.action = #selector(rediagnose)
        diagnoseButton.bezelStyle = .rounded

        killAllButton.target = self
        killAllButton.action = #selector(killAll)
        killAllButton.bezelStyle = .rounded
        killAllButton.isHidden = true

        let buttons = NSStackView(views: [spinner, diagnoseButton, killAllButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(headerStack)
        content.addSubview(scrollView)
        content.addSubview(buttons)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            headerStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            headerStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),

            buttons.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),

            stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
        ])
    }

    // MARK: - Diagnosis

    func runDiagnosis() {
        guard !isBusy else { return }
        setBusy(true)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L10n.t("正在尝试卸载并检查占用…", "Trying to eject and checking what is using it…")
        clearRows()

        let volume = self.volume
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.engine.diagnose(volume)
            DispatchQueue.main.async {
                self.render(result)
                self.setBusy(false)
            }
        }
    }

    @objc private func rediagnose() {
        runDiagnosis()
    }

    /// 仅供开发期 UI 快照使用：直接渲染给定结果，不触发真实卸载。
    func showSnapshot(_ result: DiagnosisResult) {
        render(result)
        killAllButton.isEnabled = !result.blockers.isEmpty
    }

    private func render(_ result: DiagnosisResult) {
        volume = result.volume
        titleLabel.stringValue = "\(result.volume.name)  ·  \(result.volume.mountPoint)"
        clearRows()

        if result.unmounted {
            statusLabel.textColor = .systemGreen
            statusLabel.stringValue = L10n.t(
                "已安全卸载，现在可以拔出 \(result.volume.name)。",
                "Safely ejected — you can unplug \(result.volume.name) now."
            )
            killAllButton.isHidden = true
            diagnoseButton.isEnabled = true
            addMessage(L10n.t("没有进程再占用该磁盘。", "No process is using this disk anymore."))
            return
        }

        if result.blockers.isEmpty {
            statusLabel.textColor = .systemOrange
            statusLabel.stringValue = L10n.t(
                "系统拒绝卸载，但没有找到可见的占用进程。",
                "The system refused to eject, but no visible process is blocking it."
            )
            addMessage(L10n.t(
                "可能是 Spotlight 索引、备份服务或内核级占用。\n"
                + "可以稍后重试，或临时关闭索引：sudo mdutil -i off \"\(result.volume.mountPoint)\"",
                "Spotlight indexing, a backup service, or a kernel-level holder may be responsible.\n"
                + "Try again later, or temporarily disable indexing: sudo mdutil -i off \"\(result.volume.mountPoint)\""
            ))
            killAllButton.isHidden = true
            return
        }

        statusLabel.textColor = .labelColor
        statusLabel.stringValue = Self.blockerSummary(result.blockers.count)
        killAllButton.isHidden = false
        renderedBlockers = result.blockers

        for blocker in result.blockers {
            addRow(for: blocker)
        }
    }


    private static func blockerSummary(_ count: Int) -> String {
        if L10n.language == .zh {
            return "\(count) 个进程正在阻止推出。"
        }
        return count == 1
            ? "1 process is preventing ejection."
            : "\(count) processes are preventing ejection."
    }

    // MARK: - Rows

    private func clearRows() {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        renderedBlockers = []
    }

    private func addRow(for blocker: Blocker) {
        let row = BlockerRowView(blocker: blocker) { [weak self] in
            self?.kill([blocker])
        }
        stack.addArrangedSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.widthAnchor.constraint(equalTo: stack.widthAnchor),
            row.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
        ])
    }

    private func addMessage(_ text: String) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 480
        stack.addArrangedSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(equalTo: stack.widthAnchor),
            label.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
        ])
    }

    // MARK: - Termination

    @objc private func killAll() {
        kill(renderedBlockers)
    }

    private func kill(_ blockers: [Blocker]) {
        guard !blockers.isEmpty, !isBusy else { return }

        let daemons = blockers.filter(\.isKnownSystemDaemon)
        if !daemons.isEmpty {
            let alert = NSAlert()
            let names = daemons.map(\.name).joined(separator: L10n.t("、", ", "))
            alert.messageText = L10n.t("\(names) 是系统服务", "\(names) are system services")
            alert.informativeText = L10n.t(
                "结束后它们可能被系统立即重启，占用也可能再次出现。仍要结束吗？",
                "macOS may restart them immediately and the disk may stay busy. Quit them anyway?"
            )
            alert.addButton(withTitle: L10n.t("仍要结束", "Quit anyway"))
            alert.addButton(withTitle: L10n.t("取消", "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let pids = blockers.map(\.pid)
        setBusy(true)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L10n.t("正在结束进程…", "Quitting processes…")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let notes = self.performTermination(pids: pids)
            DispatchQueue.main.async {
                self.statusLabel.stringValue = notes.isEmpty
                    ? L10n.t("进程已结束，重新检查中…", "Processes quit — re-checking…")
                    : notes.joined(separator: "\n")
                self.setBusy(false)
                self.runDiagnosis()
            }
        }
    }

    /// Terminates what the user may terminate, escalates the rest through one
    /// administrator prompt, and returns human-readable notes for the UI.
    private func performTermination(pids: [Int32]) -> [String] {
        var notes: [String] = []

        let initial = ProcessTerminator.terminate(pids, force: false)
        var escalated = initial.filter { $0.error == .notPermitted }.map(\.pid)

        let owned = pids.filter { !escalated.contains($0) }
        if !owned.isEmpty {
            let survivors = ProcessTerminator.waitForExit(owned, timeout: 2.0)
            if !survivors.isEmpty {
                _ = ProcessTerminator.terminate(survivors, force: true)
            }
        }

        if !escalated.isEmpty {
            let outcomes = ProcessTerminator.terminateAsRoot(escalated, force: true)
            for outcome in outcomes where !outcome.succeeded {
                notes.append(L10n.t("PID \(outcome.pid)：\(outcome.error?.description ?? "未知错误")", "PID \(outcome.pid): \(outcome.error?.description ?? "unknown error")"))
            }
            escalated = outcomes.filter { $0.error == .notPermitted }.map(\.pid)
        }

        return notes
    }

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        diagnoseButton.isEnabled = !busy
        killAllButton.isEnabled = !busy
        if busy {
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
        }
        for view in stack.arrangedSubviews {
            (view as? BlockerRowView)?.setEnabled(!busy)
        }
    }
}
