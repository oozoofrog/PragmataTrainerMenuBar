import AppKit
import Foundation
import PragmataTrainerCore

private struct ProcessRunResult: Sendable {
    let exitCode: Int32
    let logURL: URL
    let output: String
    let outputPreview: String

    var succeeded: Bool { exitCode == 0 }
}

private enum TrainerProcessRunner {
    static func run(_ command: TrainerCommand, actionTitle: String) async -> ProcessRunResult {
        await Task.detached(priority: .userInitiated) {
            runSync(command, actionTitle: actionTitle)
        }.value
    }

    private static func runSync(_ command: TrainerCommand, actionTitle: String) -> ProcessRunResult {
        let fileManager = FileManager.default
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("pragmata-menubar-")
            .appendingPathExtension(UUID().uuidString)

        var exitCode: Int32 = -1
        var capturedOutput = ""

        do {
            try fileManager.createDirectory(
                at: command.captureLog.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            fileManager.createFile(atPath: tempURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tempURL)
            defer { try? handle.close() }

            let process = Process()
            process.executableURL = command.executable
            process.arguments = command.arguments
            process.currentDirectoryURL = command.workingDirectory
            process.standardOutput = handle
            process.standardError = handle

            try process.run()
            process.waitUntilExit()
            exitCode = process.terminationStatus
            capturedOutput = (try? String(contentsOf: tempURL, encoding: .utf8)) ?? ""
        } catch {
            capturedOutput = "Failed to start process: \(error)"
        }

        let body = Self.logBody(
            actionTitle: actionTitle,
            command: command,
            exitCode: exitCode,
            output: capturedOutput
        )
        try? body.write(to: command.captureLog, atomically: true, encoding: .utf8)
        try? fileManager.removeItem(at: tempURL)

        return ProcessRunResult(
            exitCode: exitCode,
            logURL: command.captureLog,
            output: capturedOutput,
            outputPreview: Self.preview(capturedOutput)
        )
    }

    private static func logBody(actionTitle: String, command: TrainerCommand, exitCode: Int32, output: String) -> String {
        """
        === PRAGMATA Menu Bar Trainer ===
        date=\(Self.timestamp())
        action=\(actionTitle)
        executable=\(command.executable.path)
        arguments=\(command.arguments.map(Self.shellQuoted).joined(separator: " "))
        working_directory=\(command.workingDirectory?.path ?? "")
        exit_code=\(exitCode)

        --- output ---
        \(output)
        """
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }

    private static func preview(_ output: String) -> String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 800 else { return trimmed }
        let prefix = String(trimmed.prefix(800))
        return prefix + "\n…"
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var paths = TrainerPaths.liveDefaults()
    private var targetCache = TrainerMemoryAddressCache.empty
    private var currentReadiness: TrainerReadinessReport?
    private var isRunningAction = false
    private var progressMessage: String?

    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private let statusItemPresentation = TrainerStatusItemPresentation.default
    private let eyebrowLabel = NSTextField(labelWithString: "PRAGMATA Trainer")
    private let statusLabel = NSTextField(labelWithString: "Setup first. Apply second.")
    private let statusDetailLabel = NSTextField(labelWithString: "필요한 설정을 확인한 뒤 게임 연결을 확인하세요. 적용은 각 버튼에서 별도로 실행합니다.")
    private let badgeLabel = NSTextField(labelWithString: "OFFLINE")
    private let progressIndicator = NSProgressIndicator()
    private let cheatPanelStack = NSStackView()
    private let settingsMatrixStack = NSStackView()
    private let checkButton = NSButton(title: "게임 연결 확인", target: nil, action: #selector(checkReadiness))

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        targetCache = TrainerMemoryAddressCacheStore.load(from: paths.targetCacheURL)
        buildWindow()
        configureStatusItem()
        render(report: TrainerReadinessReport.setup(paths: paths))
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    private func buildWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "PRAGMATA Trainer"
        window.minSize = NSSize(width: 760, height: 500)
        window.center()

        let contentView = NSView()
        contentView.translatesAutoresizingMaskIntoConstraints = false
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = cgColor(.windowBackgroundColor)

        configureHeroText()
        configureButtons()

        configurePanelStacks()

        let heroCard = makeHeroCard()
        let mainContent = makeMainContent()

        let rootStack = NSStackView(views: [heroCard, mainContent])
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 14
        rootStack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        contentView.addSubview(rootStack)
        window.contentView = contentView
        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor),
            rootStack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor),
            heroCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            mainContent.widthAnchor.constraint(equalTo: rootStack.widthAnchor)
        ])

        self.window = window
    }

    private func configureHeroText() {
        eyebrowLabel.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        eyebrowLabel.textColor = .secondaryLabelColor

        statusLabel.font = .boldSystemFont(ofSize: 24)
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 2

        statusDetailLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        statusDetailLabel.textColor = .secondaryLabelColor
        statusDetailLabel.lineBreakMode = .byWordWrapping
        statusDetailLabel.maximumNumberOfLines = 2

        badgeLabel.font = .boldSystemFont(ofSize: 11)
        badgeLabel.alignment = .center
        badgeLabel.wantsLayer = true
        badgeLabel.layer?.cornerRadius = 11
        badgeLabel.layer?.masksToBounds = true
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 92).isActive = true
        badgeLabel.heightAnchor.constraint(equalToConstant: 24).isActive = true

        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isDisplayedWhenStopped = false
    }

    private func configureButtons() {
        checkButton.target = self
        checkButton.bezelStyle = .rounded
        checkButton.controlSize = .regular
        checkButton.keyEquivalent = "\r"
    }

    private func configurePanelStacks() {
        for stack in [cheatPanelStack, settingsMatrixStack] {
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.distribution = .fill
            stack.spacing = 10
        }
        settingsMatrixStack.spacing = 0
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.title = statusItemPresentation.title ?? ""
        item.button?.image = makeStatusItemImage(resourceName: statusItemPresentation.iconResourceName)
        item.button?.imagePosition = .imageOnly
        item.button?.imageScaling = .scaleProportionallyDown
        item.button?.toolTip = statusItemPresentation.toolTip
        item.button?.setAccessibilityLabel(statusItemPresentation.accessibilityLabel)
        statusItem = item
    }

    private func makeStatusItemImage(resourceName: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: resourceName, withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = false
            return image
        }

        let fallback = NSImage(systemSymbolName: "moon.stars", accessibilityDescription: statusItemPresentation.accessibilityLabel)
        fallback?.isTemplate = true
        return fallback
    }

    private func makeHeroCard() -> NSView {
        let titleRow = NSStackView(views: [progressIndicator, statusLabel])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 8

        let textStack = NSStackView(views: [eyebrowLabel, titleRow, statusDetailLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 5

        let actionStack = NSStackView(views: [badgeLabel, checkButton])
        actionStack.orientation = .vertical
        actionStack.alignment = .trailing
        actionStack.spacing = 8
        actionStack.setContentHuggingPriority(.required, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let layout = NSStackView(views: [textStack, spacer, actionStack])
        layout.orientation = .horizontal
        layout.alignment = .top
        layout.spacing = 16

        return paddedCard(layout, background: .controlBackgroundColor, cornerRadius: 16, insets: NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18))
    }

    private func makeMainContent() -> NSView {
        let cheatPanel = titledPanel(title: "Cheats", content: cheatPanelStack)
        let setupPanel = titledPanel(title: "Setup", content: settingsMatrixStack)
        cheatPanel.widthAnchor.constraint(equalToConstant: 430).isActive = true
        setupPanel.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        setupPanel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        setupPanel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(views: [cheatPanel, setupPanel])
        stack.orientation = .horizontal
        stack.alignment = .top
        stack.distribution = .fill
        stack.spacing = 14
        return stack
    }

    private func titledPanel(title: String, content: NSView) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .boldSystemFont(ofSize: 13)
        titleLabel.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [titleLabel, content])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 10

        return paddedCard(stack, background: .controlBackgroundColor, cornerRadius: 14, insets: NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
    }

    private func render(report: TrainerReadinessReport) {
        currentReadiness = report
        let presentation = TrainerConsolePresentation(report: report, progressMessage: progressMessage)
        statusLabel.stringValue = presentation.title
        statusDetailLabel.stringValue = presentation.detail
        badgeLabel.stringValue = presentation.badgeTitle
        styleBadge(presentation.badgeStyle)

        if progressMessage == nil {
            progressIndicator.stopAnimation(nil)
        } else {
            progressIndicator.startAnimation(nil)
        }

        clearArrangedSubviews(cheatPanelStack)
        clearArrangedSubviews(settingsMatrixStack)

        let cheatPanel = TrainerCheatPanelPresentation(paths: paths, report: report)
        for card in cheatPanel.cards {
            let cardView = cheatCard(for: card)
            cheatPanelStack.addArrangedSubview(cardView)
            cardView.widthAnchor.constraint(equalTo: cheatPanelStack.widthAnchor).isActive = true
        }

        let settingsMatrix = TrainerSettingsMatrixPresentation(paths: paths, cache: targetCache)
        for row in settingsMatrix.rows {
            let rowView = settingsMatrixRow(for: row)
            settingsMatrixStack.addArrangedSubview(rowView)
            rowView.widthAnchor.constraint(equalTo: settingsMatrixStack.widthAnchor).isActive = true
        }

        checkButton.isEnabled = !isRunningAction

        rebuildStatusMenu(report: report)
    }

    private func clearArrangedSubviews(_ stack: NSStackView) {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    private func rebuildStatusMenu(report: TrainerReadinessReport) {
        guard let statusItem else { return }

        let presentation = TrainerMenuPresentation(
            report: report,
            progressMessage: progressMessage,
            isRunningAction: isRunningAction
        )
        statusItem.button?.toolTip = "\(statusItemPresentation.toolTip) — \(presentation.statusTitle)"

        let menu = NSMenu()
        menu.autoenablesItems = false

        let status = NSMenuItem(title: "상태: \(presentation.statusTitle)", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        for item in presentation.items {
            let menuItem = NSMenuItem(title: item.title, action: selector(for: item.action), keyEquivalent: "")
            menuItem.target = self
            menuItem.isEnabled = item.isEnabled
            menu.addItem(menuItem)

            if item.action == .openWindow || item.action == .applyUpgradePart || item.action == .openLastLog {
                menu.addItem(.separator())
            }
        }

        statusItem.menu = menu
    }

    private func selector(for action: TrainerMenuAction) -> Selector {
        switch action {
        case .openWindow:
            return #selector(showMainWindow)
        case .checkReadiness:
            return #selector(checkReadiness)
        case .applyAmmo:
            return #selector(applyAmmoValues)
        case .applyLunaFilament:
            return #selector(applyLunaFilamentValues)
        case .applyUpgradePart:
            return #selector(applyUpgradePartValues)
        case .restoreAmmo:
            return #selector(restoreValues)
        case .openSettings:
            return #selector(openSettings)
        case .openLastLog:
            return #selector(openLastLog)
        case .quit:
            return #selector(quitApp)
        }
    }

    private func selector(for action: TrainerSettingsMatrixAction) -> Selector {
        switch action {
        case .chooseWine:
            return #selector(chooseWinePath)
        case .editBottle:
            return #selector(editBottleName)
        case .editLunaTarget:
            return #selector(editLunaTarget)
        case .editUpgradeTarget:
            return #selector(editUpgradeTarget)
        case .resetAddressCache:
            return #selector(resetAddressCache)
        case .openLastLog:
            return #selector(openLastLog)
        }
    }

    private func cheatCard(for card: TrainerCheatCardPresentation) -> NSView {
        let title = NSTextField(labelWithString: card.title)
        title.font = .boldSystemFont(ofSize: 18)

        let badge = NSTextField(labelWithString: card.badgeTitle)
        badge.font = .boldSystemFont(ofSize: 11)
        badge.textColor = .white
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.backgroundColor = cgColor(.systemGreen)
        badge.layer?.cornerRadius = 10
        badge.layer?.masksToBounds = true
        badge.setContentHuggingPriority(.required, for: .horizontal)

        let titleRow = NSStackView(views: [title, NSView(), badge])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 10

        let detail = NSTextField(labelWithString: card.detail)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byWordWrapping
        detail.maximumNumberOfLines = 2

        let primaryButton = NSButton(title: card.primaryActionTitle, target: self, action: selector(for: card.primaryAction))
        primaryButton.bezelStyle = .rounded
        primaryButton.controlSize = .large
        primaryButton.isEnabled = card.primaryActionEnabled && !isRunningAction

        var buttons: [NSView] = [primaryButton]
        if let secondaryActionTitle = card.secondaryActionTitle, let secondaryAction = card.secondaryAction {
            let secondaryButton = NSButton(title: secondaryActionTitle, target: self, action: selector(for: secondaryAction))
            secondaryButton.bezelStyle = .rounded
            secondaryButton.controlSize = .large
            secondaryButton.isEnabled = !isRunningAction
            buttons.append(secondaryButton)
        }

        let buttonRow = NSStackView(views: buttons)
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY
        buttonRow.spacing = 8

        let stack = NSStackView(views: [titleRow, detail, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        return paddedCard(stack, background: .windowBackgroundColor, cornerRadius: 12, insets: NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
    }

    private func settingsMatrixRow(for row: TrainerSettingsMatrixRow) -> NSView {
        let title = NSTextField(labelWithString: row.title)
        title.font = .boldSystemFont(ofSize: 11)
        title.textColor = .secondaryLabelColor
        title.widthAnchor.constraint(equalToConstant: 108).isActive = true
        title.setContentCompressionResistancePriority(.required, for: .horizontal)

        let detail = NSTextField(labelWithString: row.detail)
        detail.font = .systemFont(ofSize: 13, weight: .semibold)
        detail.lineBreakMode = .byTruncatingMiddle
        detail.maximumNumberOfLines = 1
        detail.setContentHuggingPriority(.defaultLow, for: .horizontal)
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let button = NSButton(title: row.actionTitle, target: self, action: selector(for: row.action))
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.widthAnchor.constraint(equalToConstant: 74).isActive = true
        button.isEnabled = !isRunningAction

        let stack = NSStackView(views: [title, detail, button])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 12

        return paddedCard(stack, background: .controlBackgroundColor, cornerRadius: 0, insets: NSEdgeInsets(top: 9, left: 12, bottom: 9, right: 12))
    }

    private func styleBadge(_ style: TrainerConsoleBadgeStyle) {
        let background: NSColor
        switch style {
        case .offline:
            background = .systemGray
        case .scanning:
            background = .systemBlue
        case .ready:
            background = .systemGreen
        case .warning:
            background = .systemOrange
        case .error:
            background = .systemRed
        }
        badgeLabel.textColor = .white
        badgeLabel.layer?.backgroundColor = cgColor(background)
    }

    private func paddedCard(
        _ content: NSView,
        background: NSColor,
        border: NSColor = .separatorColor,
        cornerRadius: CGFloat,
        insets: NSEdgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
    ) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.wantsLayer = true
        container.layer?.backgroundColor = cgColor(background)
        container.layer?.cornerRadius = cornerRadius
        container.layer?.borderWidth = border == .clear ? 0 : 1
        container.layer?.borderColor = cgColor(border)

        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: insets.left),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -insets.right),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: insets.top),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -insets.bottom)
        ])
        return container
    }

    private func cgColor(_ color: NSColor) -> CGColor {
        color.usingColorSpace(.deviceRGB)?.cgColor ?? color.cgColor
    }

    @objc private func showMainWindow() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    @objc private func checkReadiness() {
        paths = TrainerPaths.liveDefaults()
        targetCache = TrainerMemoryAddressCacheStore.load(from: paths.targetCacheURL)
        let setupReport = TrainerReadinessReport.setup(paths: paths)
        render(report: setupReport)
        guard setupReport.state != .needsSetup else { return }

        isRunningAction = true
        progressMessage = "게임에 연결 중…"
        render(report: setupReport)

        Task { [weak self] in
            guard let self else { return }
            let probeCommand = TrainerAction.probeProcess.command(paths: paths)
            progressMessage = "게임 프로세스 확인 중…"
            render(report: setupReport)
            let probeResult = await TrainerProcessRunner.run(probeCommand, actionTitle: TrainerAction.probeProcess.title)
            let report = TrainerReadinessReport.classifyConnectionProbeOutput(
                setupReport: setupReport,
                output: probeResult.output
            )
            isRunningAction = false
            progressMessage = nil
            render(report: report)
        }
    }

    @objc private func applyAmmoValues() {
        guard let readiness = currentReadiness else { return }
        let commands = TrainerActionPlan.applyAmmoCommands(paths: paths, readiness: readiness, cache: targetCache)
        guard !commands.isEmpty else {
            showError(title: "Ammo 적용 불가", message: "먼저 게임에 연결해 PRAGMATA 프로세스와 메모리 접근을 확인하세요.")
            return
        }
        let message = targetCache.hasCompleteAmmoCache
            ? "Ammo 기능만 적용합니다. 이전 주소 cache를 먼저 재검증하고 실패 시 다시 검색합니다."
            : "Ammo 기능만 적용합니다. 적용 중 대상 위치를 찾습니다."
        guard confirm(title: "Ammo를 적용할까요?", message: message) else { return }
        run(commands: commands, title: "Ammo 적용")
    }

    @objc private func applyLunaFilamentValues() {
        guard let readiness = currentReadiness else { return }
        let commands = TrainerActionPlan.applyLunaFilamentCommands(paths: paths, readiness: readiness, cache: targetCache)
        guard !commands.isEmpty else {
            showError(title: "Luna 적용 불가", message: "먼저 게임에 연결해 PRAGMATA 프로세스와 메모리 접근을 확인하세요.")
            return
        }
        let message = targetCache.lunaFilamentValueAddress == nil
            ? "적용 중 대상 위치를 찾고 Luna Filament 목표값 \(paths.lunaFilamentTarget)을 적용합니다."
            : "이전 주소 cache를 먼저 재검증하고 실패 시 다시 검색한 뒤 Luna Filament 목표값 \(paths.lunaFilamentTarget)을 적용합니다."
        guard confirm(title: "Luna Filament를 적용할까요?", message: message) else { return }
        run(commands: commands, title: "Luna 적용")
    }

    @objc private func applyUpgradePartValues() {
        guard let readiness = currentReadiness else { return }
        let commands = TrainerActionPlan.applyUpgradePartCommands(paths: paths, readiness: readiness)
        guard !commands.isEmpty else {
            showError(title: "강화 부품 적용 불가", message: "먼저 게임에 연결해 PRAGMATA 프로세스와 메모리 접근을 확인하세요.")
            return
        }
        let message = "Signature 후보가 정확히 1개일 때만 강화 부품 목표값 \(paths.upgradePartTarget)을 적용합니다. 후보가 없거나 여러 개면 쓰지 않습니다."
        guard confirm(title: "강화 부품을 적용할까요?", message: message) else { return }
        run(commands: commands, title: "강화 부품 적용")
    }

    @objc private func scanUpgradePartValues() {
        guard let readiness = currentReadiness else { return }
        let commands = TrainerActionPlan.scanUpgradePartCommands(paths: paths, readiness: readiness)
        guard !commands.isEmpty else {
            showError(title: "강화 부품 조사 불가", message: "먼저 게임에 연결해 PRAGMATA 프로세스와 메모리 접근을 확인하세요.")
            return
        }
        run(commands: commands, title: "강화 부품 조사")
    }

    @objc private func restoreValues() {
        guard confirm(title: "탄약을 원복할까요?", message: "Luna Filament는 고정 원복값이 없어서 자동 원복하지 않습니다.") else { return }
        run(commands: TrainerActionPlan.restoreCommands(paths: paths, cache: targetCache), title: "탄약 원복")
    }

    private func run(commands: [TrainerCommand], title: String) {
        isRunningAction = true
        progressMessage = "실행 중: \(title)"
        if let report = currentReadiness { render(report: report) }

        Task { [weak self] in
            guard let self else { return }
            var results: [ProcessRunResult] = []
            for (index, command) in commands.enumerated() {
                let result = await TrainerProcessRunner.run(command, actionTitle: "\(title) \(index + 1)/\(commands.count)")
                results.append(result)
                if !result.succeeded { break }
            }
            isRunningAction = false
            progressMessage = nil
            updateTargetCache(from: results)
            if let report = currentReadiness { render(report: report) }
            showCommandResults(title: title, results: results)
        }
    }

    private func updateTargetCache(from results: [ProcessRunResult]) {
        let combinedOutput = results.map(\.output).joined(separator: "\n")
        let updated = targetCache.merging(output: combinedOutput)
        guard updated != targetCache else { return }
        targetCache = updated
        try? TrainerMemoryAddressCacheStore.save(updated, to: paths.targetCacheURL)
    }

    private func showCommandResults(title: String, results: [ProcessRunResult]) {
        let succeeded = results.allSatisfy(\.succeeded)
        let summary = results.enumerated().map { index, result in
            "#\(index + 1) exit_code=\(result.exitCode) log=\(result.logURL.path)\n\(result.outputPreview)"
        }.joined(separator: "\n\n")

        let alert = NSAlert()
        alert.messageText = succeeded ? "\(title) 완료" : "\(title) 실패"
        alert.informativeText = summary.isEmpty ? "실행된 명령이 없습니다." : summary
        alert.addButton(withTitle: "확인")
        alert.addButton(withTitle: "로그 열기")
        if alert.runModal() == .alertSecondButtonReturn {
            openLastLog()
        }
    }

    private func confirm(title: String, message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "실행")
        alert.addButton(withTitle: "취소")
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func chooseWinePath() {
        chooseWine()
    }

    @objc private func editBottleName() {
        let alert = NSAlert()
        alert.messageText = "Bottle 이름"
        alert.informativeText = "CrossOver bottle 이름만 수정합니다."

        let input = NSTextField(string: paths.bottleName)
        input.widthAnchor.constraint(equalToConstant: 240).isActive = true
        alert.accessoryView = input

        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        updateConfig { config in
            config.bottleName = input.stringValue
        }
    }

    @objc private func editLunaTarget() {
        let alert = NSAlert()
        alert.messageText = "Luna Target"
        alert.informativeText = "Luna Filament 목표값만 수정합니다."

        let input = NSTextField(string: String(paths.lunaFilamentTarget))
        input.widthAnchor.constraint(equalToConstant: 240).isActive = true
        alert.accessoryView = input

        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let trimmed = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value >= 0 else {
            showError(title: "목표값 오류", message: "0 이상의 정수를 입력하세요.")
            return
        }
        updateConfig { config in
            config.lunaFilamentTarget = value
        }
    }

    @objc private func editUpgradeTarget() {
        let alert = NSAlert()
        alert.messageText = "Upgrade Target"
        alert.informativeText = "강화 부품 목표값만 수정합니다."

        let input = NSTextField(string: String(paths.upgradePartTarget))
        input.widthAnchor.constraint(equalToConstant: 240).isActive = true
        alert.accessoryView = input

        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let trimmed = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value >= 0 else {
            showError(title: "목표값 오류", message: "0 이상의 정수를 입력하세요.")
            return
        }
        updateConfig { config in
            config.upgradePartTarget = value
        }
    }

    @objc private func resetAddressCache() {
        guard confirm(title: "Address Cache를 초기화할까요?", message: "다음 적용은 full scan으로 target을 다시 찾습니다.") else { return }
        targetCache = .empty
        try? TrainerMemoryAddressCacheStore.save(targetCache, to: paths.targetCacheURL)
        if let report = currentReadiness { render(report: report) }
    }

    @objc private func openSettings() {
        let alert = NSAlert()
        alert.messageText = "설정"
        alert.informativeText = "이 trainer에 필요한 값만 수정합니다. PRAGMATA 폴더나 PRAGMATA.exe 위치는 필요하지 않습니다."

        let lunaInput = NSTextField(string: String(paths.lunaFilamentTarget))
        let upgradeInput = NSTextField(string: String(paths.upgradePartTarget))
        let bottleInput = NSTextField(string: paths.bottleName)
        let wineLabel = NSTextField(labelWithString: paths.wine.path)
        wineLabel.lineBreakMode = .byTruncatingMiddle
        wineLabel.maximumNumberOfLines = 1

        lunaInput.widthAnchor.constraint(equalToConstant: 240).isActive = true
        upgradeInput.widthAnchor.constraint(equalToConstant: 240).isActive = true
        bottleInput.widthAnchor.constraint(equalToConstant: 240).isActive = true
        wineLabel.widthAnchor.constraint(equalToConstant: 240).isActive = true

        let form = NSGridView(views: [
            [formLabel("Luna 목표값"), lunaInput],
            [formLabel("강화 부품"), upgradeInput],
            [formLabel("Bottle 이름"), bottleInput],
            [formLabel("Wine 경로"), wineLabel]
        ])
        form.columnSpacing = 8
        form.rowSpacing = 8
        form.column(at: 0).xPlacement = .trailing
        form.column(at: 1).xPlacement = .fill
        form.setFrameSize(NSSize(width: 380, height: 112))
        alert.accessoryView = form

        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "Wine 선택")
        alert.addButton(withTitle: "Wine 자동 탐색")
        alert.addButton(withTitle: "취소")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let trimmedLuna = lunaInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let lunaValue = Int(trimmedLuna), lunaValue >= 0 else {
                showError(title: "목표값 오류", message: "0 이상의 정수를 입력하세요.")
                return
            }
            let trimmedUpgrade = upgradeInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let upgradeValue = Int(trimmedUpgrade), upgradeValue >= 0 else {
                showError(title: "목표값 오류", message: "0 이상의 정수를 입력하세요.")
                return
            }
            updateConfig { config in
                config.lunaFilamentTarget = lunaValue
                config.upgradePartTarget = upgradeValue
                config.bottleName = bottleInput.stringValue
            }
        case .alertSecondButtonReturn:
            chooseWine()
        case .alertThirdButtonReturn:
            autoDetectWine()
        default:
            break
        }
    }

    private func autoDetectWine() {
        updateConfig { config in
            config.winePath = nil
        }
    }

    private func chooseWine() {
        let panel = NSOpenPanel()
        panel.title = "CrossOver wine 실행 파일 선택"
        panel.prompt = "선택"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = paths.wine.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        updateConfig { config in
            config.winePath = url.path
        }
    }

    private func formLabel(_ value: String) -> NSTextField {
        let label = NSTextField(labelWithString: value)
        label.alignment = .right
        label.textColor = .secondaryLabelColor
        label.widthAnchor.constraint(equalToConstant: 84).isActive = true
        return label
    }

    private func updateConfig(_ mutate: (inout TrainerUserConfig) -> Void) {
        var config = TrainerConfigStore.load(from: paths.configURL) ?? TrainerUserConfig()
        mutate(&config)
        do {
            try TrainerConfigStore.save(config, to: paths.configURL)
            paths = TrainerPaths.makeDefaults(userConfig: config)
            targetCache = TrainerMemoryAddressCacheStore.load(from: paths.targetCacheURL)
            render(report: TrainerReadinessReport.setup(paths: paths))
        } catch {
            showError(title: "설정 저장 실패", message: error.localizedDescription)
        }
    }

    private func showError(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "확인")
        alert.runModal()
    }

    private func showInfo(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "확인")
        alert.runModal()
    }

    @objc private func openLastLog() {
        guard let log = paths.latestLog() else {
            let alert = NSAlert()
            alert.messageText = "열 로그가 없습니다"
            alert.informativeText = "아직 trainer 실행 로그를 찾지 못했습니다. 먼저 스캔 또는 적용 작업을 실행하세요."
            alert.addButton(withTitle: "확인")
            alert.runModal()
            return
        }
        NSWorkspace.shared.open(log)
    }
}

private let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.run()
