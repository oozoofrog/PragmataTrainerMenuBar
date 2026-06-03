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
    private var currentReadiness: TrainerReadinessReport?
    private var isRunningAction = false

    private var window: NSWindow?
    private let statusLabel = NSTextField(labelWithString: "준비 상태를 확인하세요")
    private let checklistStack = NSStackView()
    private let checkButton = NSButton(title: "준비 상태 확인", target: nil, action: #selector(checkReadiness))
    private let applyButton = NSButton(title: "값 적용…", target: nil, action: #selector(applyValues))
    private let restoreButton = NSButton(title: "탄약 원복…", target: nil, action: #selector(restoreValues))
    private let logButton = NSButton(title: "마지막 로그 열기", target: nil, action: #selector(openLastLog))
    private let settingsButton = NSButton(title: "설정…", target: nil, action: #selector(openSettings))

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildWindow()
        render(report: TrainerReadinessReport.setup(paths: paths))
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "PRAGMATA Trainer"
        window.center()

        let contentView = NSView()
        contentView.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 0

        checklistStack.orientation = .vertical
        checklistStack.alignment = .leading
        checklistStack.spacing = 8

        let buttonStack = NSStackView(views: [checkButton, applyButton, restoreButton, logButton, settingsButton])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.spacing = 8
        buttonStack.distribution = .fillProportionally

        for button in [checkButton, applyButton, restoreButton, logButton, settingsButton] {
            button.target = self
        }

        let rootStack = NSStackView(views: [statusLabel, checklistStack, buttonStack])
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 16
        rootStack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        contentView.addSubview(rootStack)
        window.contentView = contentView
        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor),
            rootStack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor),
            checklistStack.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: rootStack.widthAnchor)
        ])

        self.window = window
    }

    private func render(report: TrainerReadinessReport) {
        currentReadiness = report
        statusLabel.stringValue = statusText(for: report)

        for view in checklistStack.arrangedSubviews {
            checklistStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        for check in report.checks {
            checklistStack.addArrangedSubview(checkRow(for: check))
        }

        checkButton.isEnabled = !isRunningAction
        applyButton.isEnabled = report.state == .applyReady && !isRunningAction
        restoreButton.isEnabled = !isRunningAction
        settingsButton.isEnabled = !isRunningAction
    }

    private func checkRow(for check: TrainerReadinessCheck) -> NSView {
        let title = NSTextField(labelWithString: "\(mark(for: check.status)) \(check.title)")
        title.font = .systemFont(ofSize: NSFont.systemFontSize)

        let detail = NSTextField(labelWithString: check.detail)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        detail.maximumNumberOfLines = 2

        let stack = NSStackView(views: [title, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.widthAnchor.constraint(lessThanOrEqualToConstant: 500).isActive = true
        return stack
    }

    private func statusText(for report: TrainerReadinessReport) -> String {
        switch report.state {
        case .needsSetup:
            return "설정이 필요합니다. Wine 경로와 bottle 이름을 확인하세요."
        case .gameNotRunning:
            return "PRAGMATA.exe를 찾지 못했습니다. 게임을 실행한 뒤 다시 확인하세요."
        case .gameDetected:
            return "게임은 감지됐지만 적용 대상 일부를 찾지 못했습니다."
        case .applyReady:
            return "적용 준비 완료"
        case .failed(let message):
            return "준비 상태 확인 실패: \(message)"
        }
    }

    private func mark(for status: TrainerReadinessCheckStatus) -> String {
        switch status {
        case .passed: return "✅"
        case .failed: return "❌"
        case .pending: return "⏳"
        }
    }

    @objc private func checkReadiness() {
        paths = TrainerPaths.liveDefaults()
        let setupReport = TrainerReadinessReport.setup(paths: paths)
        render(report: setupReport)
        guard setupReport.state != .needsSetup else { return }

        isRunningAction = true
        render(report: setupReport)

        Task { [weak self] in
            guard let self else { return }
            let ammoCommand = TrainerAction.scanAmmo.command(paths: paths)
            let lunaCommand = TrainerAction.scanLunaFilament.command(paths: paths)
            let ammoResult = await TrainerProcessRunner.run(ammoCommand, actionTitle: TrainerAction.scanAmmo.title)
            let lunaResult = await TrainerProcessRunner.run(lunaCommand, actionTitle: TrainerAction.scanLunaFilament.title)
            let report = TrainerReadinessReport.classifyProbeOutputs(
                setupReport: setupReport,
                ammoOutput: ammoResult.output,
                lunaOutput: lunaResult.output
            )
            isRunningAction = false
            render(report: report)
        }
    }

    @objc private func applyValues() {
        guard let readiness = currentReadiness else { return }
        let commands = TrainerActionPlan.applyCommands(paths: paths, readiness: readiness)
        guard !commands.isEmpty else {
            showError(title: "값 적용 불가", message: "준비 상태가 applyReady가 아닙니다. 먼저 준비 상태 확인을 실행하세요.")
            return
        }
        guard confirm(title: "값을 적용할까요?", message: "탄약과 루나 필라멘트를 적용합니다. Luna Filament 목표값: \(paths.lunaFilamentTarget)") else { return }
        run(commands: commands, title: "값 적용")
    }

    @objc private func restoreValues() {
        guard confirm(title: "탄약을 원복할까요?", message: "Luna Filament는 고정 원복값이 없어서 자동 원복하지 않습니다.") else { return }
        run(commands: TrainerActionPlan.restoreCommands(paths: paths), title: "탄약 원복")
    }

    private func run(commands: [TrainerCommand], title: String) {
        isRunningAction = true
        if let report = currentReadiness { render(report: report) }
        statusLabel.stringValue = "실행 중: \(title)"

        Task { [weak self] in
            guard let self else { return }
            var results: [ProcessRunResult] = []
            for (index, command) in commands.enumerated() {
                let result = await TrainerProcessRunner.run(command, actionTitle: "\(title) \(index + 1)/\(commands.count)")
                results.append(result)
                if !result.succeeded { break }
            }
            isRunningAction = false
            if let report = currentReadiness { render(report: report) }
            showCommandResults(title: title, results: results)
        }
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

    @objc private func openSettings() {
        let alert = NSAlert()
        alert.messageText = "설정"
        alert.informativeText = "이 trainer에 필요한 정보만 설정합니다. PRAGMATA 폴더나 PRAGMATA.exe 위치는 필요하지 않습니다."
        alert.addButton(withTitle: "Luna 목표값")
        alert.addButton(withTitle: "Wine 자동 탐색")
        alert.addButton(withTitle: "Wine 선택")
        alert.addButton(withTitle: "Bottle 이름")
        alert.addButton(withTitle: "취소")

        let selectedButton = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        switch selectedButton {
        case 0:
            chooseLunaFilamentTarget()
        case 1:
            autoDetectWine()
        case 2:
            chooseWine()
        case 3:
            chooseBottleName()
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

    private func chooseBottleName() {
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.stringValue = paths.bottleName

        let alert = NSAlert()
        alert.messageText = "Bottle 이름"
        alert.informativeText = "PRAGMATA가 실행되는 CrossOver bottle 이름만 입력하세요. 기본값은 Steam입니다."
        alert.accessoryView = input
        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        updateConfig { config in
            config.bottleName = input.stringValue
        }
    }

    private func chooseLunaFilamentTarget() {
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.stringValue = String(paths.lunaFilamentTarget)

        let alert = NSAlert()
        alert.messageText = "Luna Filament 목표값"
        alert.informativeText = "적용할 Luna Filament 값을 입력하세요. 9999로 제한하지 않습니다."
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

    private func updateConfig(_ mutate: (inout TrainerUserConfig) -> Void) {
        var config = TrainerConfigStore.load(from: paths.configURL) ?? TrainerUserConfig()
        mutate(&config)
        do {
            try TrainerConfigStore.save(config, to: paths.configURL)
            paths = TrainerPaths.makeDefaults(userConfig: config)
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
