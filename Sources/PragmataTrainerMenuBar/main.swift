import AppKit
import Foundation
import PragmataTrainerCore

private struct ProcessRunResult: Sendable {
    let exitCode: Int32
    let logURL: URL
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
    private var statusItem: NSStatusItem?
    private var currentStatus = "준비됨"
    private var isRunningAction = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.button?.title = "PRAGMATA"
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.addItem(disabledItem("상태: \(currentStatus)"))
        menu.addItem(NSMenuItem.separator())

        menu.addItem(disabledItem("쓰기 작업"))
        addAction(.applyInfiniteAmmo, to: menu)
        addAction(.patchLunaFilament, to: menu)
        addAction(.restoreAmmo, to: menu)
        addAction(.restoreLunaFilament, to: menu)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(disabledItem("읽기/진단"))
        addAction(.scanAmmo, to: menu)
        addAction(.scanLunaFilament, to: menu)
        addAction(.scanResourcePairsNonzero, to: menu)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(disabledItem("설정"))
        menu.addItem(menuItem("자동 탐색 다시 실행", action: #selector(reloadAutoDetectedPaths)))
        menu.addItem(menuItem("CrossOver wine 선택…", action: #selector(chooseWine)))
        menu.addItem(menuItem("PRAGMATA 폴더 선택…", action: #selector(chooseGameFolder)))
        menu.addItem(menuItem("Bottle 이름 설정…", action: #selector(setBottleName)))
        menu.addItem(menuItem("설정 파일 위치 열기", action: #selector(openConfigLocation)))
        menu.addItem(menuItem("설정 초기화", action: #selector(resetConfig)))

        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("경로/실행 상태 확인", action: #selector(checkStatus)))
        menu.addItem(menuItem("마지막 로그 열기", action: #selector(openLastLog)))
        menu.addItem(menuItem("게임 폴더 열기", action: #selector(openGameFolder)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("종료", action: #selector(quit)))

        statusItem?.menu = menu
    }

    private func addAction(_ action: TrainerAction, to menu: NSMenu) {
        let suffix = action.isWriteAction ? "…" : ""
        let item = menuItem(action.title + suffix, action: #selector(runTrainerAction(_:)))
        item.representedObject = action.rawValue
        item.isEnabled = !isRunningAction
        menu.addItem(item)
    }

    private func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func runTrainerAction(_ sender: NSMenuItem) {
        guard
            let rawValue = sender.representedObject as? String,
            let action = TrainerAction(rawValue: rawValue)
        else { return }

        isRunningAction = true
        currentStatus = "실행 중: \(action.title)"
        rebuildMenu()

        let command = action.command(paths: paths)
        Task { [weak self] in
            let result = await TrainerProcessRunner.run(command, actionTitle: action.title)
            self?.finish(action: action, result: result)
        }
    }

    private func finish(action: TrainerAction, result: ProcessRunResult) {
        isRunningAction = false
        currentStatus = result.succeeded ? "완료: \(action.title)" : "실패: \(action.title) (exit \(result.exitCode))"
        rebuildMenu()
        showResultAlert(action: action, result: result)
    }

    private func showResultAlert(action: TrainerAction, result: ProcessRunResult) {
        let alert = NSAlert()
        alert.messageText = result.succeeded ? "\(action.title) 완료" : "\(action.title) 실패"
        alert.informativeText = "exit_code=\(result.exitCode)\nlog=\(result.logURL.path)\n\n\(result.outputPreview)"
        alert.addButton(withTitle: "확인")
        alert.addButton(withTitle: "로그 열기")
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(result.logURL)
        }
    }

    @objc private func checkStatus() {
        let diagnostics = paths.diagnostics.map { diagnostic in
            let mark = diagnostic.exists ? "✅" : "❌"
            return "\(mark) \(diagnostic.label)\n   \(diagnostic.url.path)"
        }.joined(separator: "\n")
        let running = Self.isPragmataRunning() ? "✅ PRAGMATA.exe 실행 중" : "⚠️ PRAGMATA.exe 미감지"

        let alert = NSAlert()
        alert.messageText = "PRAGMATA Trainer 상태"
        alert.informativeText = "Bottle: \(paths.bottleName)\nConfig: \(paths.configURL.path)\n" + running + "\n\n" + diagnostics
        alert.addButton(withTitle: "확인")
        alert.runModal()
    }


    @objc private func reloadAutoDetectedPaths() {
        paths = TrainerPaths.liveDefaults()
        currentStatus = "경로 다시 탐색됨"
        rebuildMenu()
        checkStatus()
    }

    @objc private func chooseWine() {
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

    @objc private func chooseGameFolder() {
        let panel = NSOpenPanel()
        panel.title = "PRAGMATA 설치 폴더 선택"
        panel.message = "Steam steamapps/common/PRAGMATA 폴더를 선택하세요."
        panel.prompt = "선택"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = paths.gameRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        updateConfig { config in
            config.gameRootPath = url.path
        }
    }

    @objc private func setBottleName() {
        let alert = NSAlert()
        alert.messageText = "CrossOver Bottle 이름"
        alert.informativeText = "CrossOver에서 보이는 bottle 이름을 입력하세요. 보통 Steam 입니다."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = paths.bottleName
        alert.accessoryView = field
        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        updateConfig { config in
            config.bottleName = name
        }
    }

    @objc private func openConfigLocation() {
        try? FileManager.default.createDirectory(at: paths.configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        NSWorkspace.shared.open(paths.configURL.deletingLastPathComponent())
    }

    @objc private func resetConfig() {
        do {
            try TrainerConfigStore.reset(at: paths.configURL)
            paths = TrainerPaths.liveDefaults()
            currentStatus = "설정 초기화됨"
            rebuildMenu()
        } catch {
            showError(title: "설정 초기화 실패", message: error.localizedDescription)
        }
    }

    private func updateConfig(_ mutate: (inout TrainerUserConfig) -> Void) {
        var config = TrainerConfigStore.load(from: paths.configURL) ?? TrainerUserConfig()
        mutate(&config)
        do {
            try TrainerConfigStore.save(config, to: paths.configURL)
            paths = TrainerPaths.makeDefaults(userConfig: config)
            currentStatus = "설정 저장됨"
            rebuildMenu()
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

    @objc private func openGameFolder() {
        NSWorkspace.shared.open(paths.gameRoot)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private static func isPragmataRunning() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-f", "PRAGMATA.exe"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

private let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.run()
