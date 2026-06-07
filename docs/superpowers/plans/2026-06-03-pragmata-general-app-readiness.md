# PRAGMATA General App Readiness Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert `PragmataTrainerMenuBar` from a menu-bar command launcher into a normal macOS window app that shows readiness and runs a safe apply wizard.

**Architecture:** Keep path discovery, command construction, readiness classification, and apply sequencing in `PragmataTrainerCore`; make the AppKit executable render a single window and call the core through small async runner methods. Preserve the existing CrossOver/Steam trainer route and treat Windows-side probe output as the source of truth for apply readiness.

**Tech Stack:** Swift 6, SwiftPM, AppKit, XCTest, bundled Windows trainer `.exe` tools, shell `script/build_and_run.sh` for app bundle creation.

---

## Scope and current working tree constraints

The repository currently has uncommitted changes in these files before implementation starts:

- `README.md`
- `Sources/PragmataTrainerCore/TrainerCore.swift`
- `Sources/PragmataTrainerMenuBar/main.swift`
- `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
- `script/build_and_run.sh`
- untracked `default.profraw`

Do not reset or overwrite these changes. Treat them as the current baseline and inspect each diff before editing. The new plan file itself may remain uncommitted until the implementation phase starts.

## File structure

- Modify `Sources/PragmataTrainerCore/TrainerCore.swift`
  - Add readiness model types.
  - Add pure setup/report builders.
  - Add pure scan-output classifiers.
  - Add apply/restore command sequencing helpers.
- Modify `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
  - Add TDD coverage for readiness states, scan parsing, and command sequencing.
- Replace most of `Sources/PragmataTrainerMenuBar/main.swift`
  - Remove `NSStatusItem` menu structure.
  - Add a normal `NSWindow` with status label, checklist view, buttons, and settings sheet/dialog helpers.
  - Reuse the existing `TrainerProcessRunner` pattern for command execution and log capture.
- Modify `script/build_and_run.sh`
  - Remove `LSUIElement` from generated `Info.plist`.
  - Verify app launch as a normal app.
- Modify `README.md`
  - Replace menu-bar usage with general app workflow and readiness states.

## Task 0: Protect the current baseline

**Files:**
- Read only: `README.md`
- Read only: `Sources/PragmataTrainerCore/TrainerCore.swift`
- Read only: `Sources/PragmataTrainerMenuBar/main.swift`
- Read only: `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
- Read only: `script/build_and_run.sh`

- [ ] **Step 1: Record current status**

Run:

```bash
git status --short --branch
git diff --stat
```

Expected: existing modified files remain visible. Do not run `git reset`, `git checkout --`, or `git clean`.

- [ ] **Step 2: Inspect current UI and core diffs before editing**

Run:

```bash
git diff -- Sources/PragmataTrainerCore/TrainerCore.swift Sources/PragmataTrainerMenuBar/main.swift Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift script/build_and_run.sh README.md
```

Expected: understand the existing installer/settings changes so the normal-window rewrite preserves useful behavior.

- [ ] **Step 3: Remove only generated coverage artifact if it is confirmed unused**

Run:

```bash
if [ -f default.profraw ]; then rm default.profraw; fi
git status --short
```

Expected: `default.profraw` disappears; no tracked file changes are reverted.

## Task 1: Add readiness model tests first

**Files:**
- Modify: `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
- Modify after RED: `Sources/PragmataTrainerCore/TrainerCore.swift`

- [ ] **Step 1: Write failing tests for setup readiness**

Append these tests inside `final class TrainerCoreTests` before the helper method:

```swift
func testReadinessNeedsSetupWhenWineGameRootAndToolsAreMissing() throws {
    let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    let missingWine = temp.appendingPathComponent("missing-wine")
    let missingGameRoot = temp.appendingPathComponent("missing-game/PRAGMATA", isDirectory: true)
    let config = TrainerUserConfig(winePath: missingWine.path, bottleName: "Steam", gameRootPath: missingGameRoot.path)
    let paths = TrainerPaths.makeDefaults(
        resourceRoot: temp,
        homeDirectory: temp,
        environment: [:],
        crossoverAppCandidates: [],
        bottleRoots: [],
        userConfig: config
    )

    let report = TrainerReadinessReport.setup(paths: paths)

    XCTAssertEqual(report.state, .needsSetup)
    XCTAssertTrue(report.checks.contains { $0.title == "CrossOver wine" && $0.status == .failed })
    XCTAssertTrue(report.checks.contains { $0.title == "PRAGMATA folder" && $0.status == .failed })
    XCTAssertTrue(report.checks.contains { $0.title == "Trainer tools" && $0.status == .failed })
}

func testReadinessSetupPassesWhenRequiredPathsExist() throws {
    let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    let wine = temp.appendingPathComponent("CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine")
    try FileManager.default.createDirectory(at: wine.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: wine)
    let tools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
    let gameRoot = temp.appendingPathComponent("PRAGMATA", isDirectory: true)
    try FileManager.default.createDirectory(at: gameRoot, withIntermediateDirectories: true)
    let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam", gameRootPath: gameRoot.path)

    let paths = TrainerPaths.makeDefaults(
        resourceRoot: temp,
        homeDirectory: temp,
        environment: [:],
        crossoverAppCandidates: [],
        bottleRoots: [],
        userConfig: config
    )

    XCTAssertEqual(paths.packagedTrainerToolRoot, tools)
    let report = TrainerReadinessReport.setup(paths: paths)

    XCTAssertEqual(report.state, .gameNotRunning)
    XCTAssertTrue(report.checks.allSatisfy { $0.status == .passed || $0.status == .pending })
}
```

- [ ] **Step 2: Run tests and verify RED**

Run:

```bash
swift test --filter TrainerCoreTests/testReadinessNeedsSetupWhenWineGameRootAndToolsAreMissing
```

Expected: compile failure or test failure because `TrainerReadinessReport` and readiness check types do not exist.

- [ ] **Step 3: Add minimal readiness types and setup report**

Add this code in `Sources/PragmataTrainerCore/TrainerCore.swift` after `PathDiagnostic`:

```swift
public enum TrainerReadinessState: Equatable, Sendable {
    case needsSetup
    case gameNotRunning
    case gameDetected
    case applyReady
    case failed(String)
}

public enum TrainerReadinessCheckStatus: Equatable, Sendable {
    case passed
    case failed
    case pending
}

public struct TrainerReadinessCheck: Equatable, Sendable {
    public let title: String
    public let status: TrainerReadinessCheckStatus
    public let detail: String

    public init(title: String, status: TrainerReadinessCheckStatus, detail: String) {
        self.title = title
        self.status = status
        self.detail = detail
    }
}

public struct TrainerReadinessReport: Equatable, Sendable {
    public let state: TrainerReadinessState
    public let checks: [TrainerReadinessCheck]
    public let logURL: URL?

    public init(state: TrainerReadinessState, checks: [TrainerReadinessCheck], logURL: URL? = nil) {
        self.state = state
        self.checks = checks
        self.logURL = logURL
    }

    public static func setup(paths: TrainerPaths, fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> TrainerReadinessReport {
        let wineOK = fileExists(paths.wine)
        let gameRootOK = fileExists(paths.gameRoot)
        let toolsOK = fileExists(paths.trainer) && fileExists(paths.lunaPatch) && fileExists(paths.resourceProbe)
        let checks = [
            TrainerReadinessCheck(title: "CrossOver wine", status: wineOK ? .passed : .failed, detail: paths.wine.path),
            TrainerReadinessCheck(title: "PRAGMATA folder", status: gameRootOK ? .passed : .failed, detail: paths.gameRoot.path),
            TrainerReadinessCheck(title: "Trainer tools", status: toolsOK ? .passed : .failed, detail: paths.trainer.deletingLastPathComponent().path),
            TrainerReadinessCheck(title: "Game process", status: .pending, detail: "Run readiness check to detect PRAGMATA.exe"),
            TrainerReadinessCheck(title: "Memory access", status: .pending, detail: "Run readiness check to verify OpenProcess"),
            TrainerReadinessCheck(title: "Apply targets", status: .pending, detail: "Run readiness check to scan ammo and Luna Filament")
        ]
        return TrainerReadinessReport(state: (wineOK && gameRootOK && toolsOK) ? .gameNotRunning : .needsSetup, checks: checks)
    }
}
```

- [ ] **Step 4: Run tests and verify GREEN**

Run:

```bash
swift test --filter TrainerCoreTests/testReadiness
```

Expected: both readiness setup tests pass.

- [ ] **Step 5: Commit Task 1**

Run:

```bash
git add Sources/PragmataTrainerCore/TrainerCore.swift Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift
git commit -m "Add trainer readiness setup model"
```

Expected: commit includes only readiness model and tests.

## Task 2: Add scan-output classification tests and implementation

**Files:**
- Modify: `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
- Modify after RED: `Sources/PragmataTrainerCore/TrainerCore.swift`

- [ ] **Step 1: Write failing tests for probe output parsing**

Append these tests inside `TrainerCoreTests` before `makeTrainerToolRoot`:

```swift
func testReadinessClassifiesMissingProcessOutputAsGameNotRunning() {
    let setup = TrainerReadinessReport(
        state: .gameNotRunning,
        checks: [
            TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
            TrainerReadinessCheck(title: "PRAGMATA folder", status: .passed, detail: "/PRAGMATA"),
            TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
        ]
    )

    let report = TrainerReadinessReport.classifyProbeOutputs(
        setupReport: setup,
        ammoOutput: "pid=0\n",
        lunaOutput: "pid=0\n"
    )

    XCTAssertEqual(report.state, .gameNotRunning)
    XCTAssertTrue(report.checks.contains { $0.title == "Game process" && $0.status == .failed })
}

func testReadinessClassifiesOpenProcessOkWithoutTargetsAsGameDetected() {
    let setup = TrainerReadinessReport(
        state: .gameNotRunning,
        checks: [
            TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
            TrainerReadinessCheck(title: "PRAGMATA folder", status: .passed, detail: "/PRAGMATA"),
            TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
        ]
    )

    let report = TrainerReadinessReport.classifyProbeOutputs(
        setupReport: setup,
        ammoOutput: "pid=2088\nopen_process=ok gle=0\nammo_summary regions=1 readable=1 scanned_mb_approx=1 original_matches=0 boosted_matches=0 infinite_matches=0 writes=0 write_failures=0\n",
        lunaOutput: "pid=2088\nopen_process=ok gle=0\nluna_patch_summary regions=1 readable=1 scanned_mb_approx=1 direct_old=0 direct_new=0 writes=0 fails=0 old_value=123 new_value=9999 restore_value=123\n"
    )

    XCTAssertEqual(report.state, .gameDetected)
    XCTAssertTrue(report.checks.contains { $0.title == "Memory access" && $0.status == .passed })
    XCTAssertTrue(report.checks.contains { $0.title == "Apply targets" && $0.status == .failed })
}

func testReadinessClassifiesAmmoAndLunaTargetsAsApplyReady() {
    let setup = TrainerReadinessReport(
        state: .gameNotRunning,
        checks: [
            TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
            TrainerReadinessCheck(title: "PRAGMATA folder", status: .passed, detail: "/PRAGMATA"),
            TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
        ]
    )

    let report = TrainerReadinessReport.classifyProbeOutputs(
        setupReport: setup,
        ammoOutput: "pid=2088\nopen_process=ok gle=0\nammo_summary regions=10 readable=5 scanned_mb_approx=50 original_matches=11 boosted_matches=0 infinite_matches=0 writes=0 write_failures=0\n",
        lunaOutput: "pid=2088\nopen_process=ok gle=0\ndirect_pair old hash_addr=0x1 value_addr=0x5 value=123\nluna_patch_summary regions=10 readable=5 scanned_mb_approx=50 direct_old=1 direct_new=0 writes=0 fails=0 old_value=123 new_value=9999 restore_value=123\n"
    )

    XCTAssertEqual(report.state, .applyReady)
    XCTAssertTrue(report.checks.contains { $0.title == "Apply targets" && $0.status == .passed })
}
```

- [ ] **Step 2: Run tests and verify RED**

Run:

```bash
swift test --filter TrainerCoreTests/testReadinessClassifies
```

Expected: compile failure because `classifyProbeOutputs` does not exist.

- [ ] **Step 3: Add pure parser helpers**

Add this code inside `TrainerReadinessReport` after `setup(paths:fileExists:)`:

```swift
public static func classifyProbeOutputs(setupReport: TrainerReadinessReport, ammoOutput: String, lunaOutput: String) -> TrainerReadinessReport {
    guard setupReport.state != .needsSetup else { return setupReport }

    let combined = ammoOutput + "\n" + lunaOutput
    let pidMissing = combined.contains("pid=0") || combined.localizedCaseInsensitiveContains("PRAGMATA.exe was not found")
    let openOK = combined.contains("open_process=ok")
    let ammoReady = Self.integerValue(named: "original_matches", in: ammoOutput) > 0
        || Self.integerValue(named: "boosted_matches", in: ammoOutput) > 0
        || Self.integerValue(named: "infinite_matches", in: ammoOutput) > 0
    let lunaReady = Self.integerValue(named: "direct_old", in: lunaOutput) > 0
        || Self.integerValue(named: "direct_new", in: lunaOutput) > 0

    var checks = setupReport.checks.filter { $0.title != "Game process" && $0.title != "Memory access" && $0.title != "Apply targets" }

    if pidMissing {
        checks.append(TrainerReadinessCheck(title: "Game process", status: .failed, detail: "PRAGMATA.exe was not found"))
        checks.append(TrainerReadinessCheck(title: "Memory access", status: .pending, detail: "Start PRAGMATA and enter gameplay"))
        checks.append(TrainerReadinessCheck(title: "Apply targets", status: .pending, detail: "Run readiness after the game is loaded"))
        return TrainerReadinessReport(state: .gameNotRunning, checks: checks)
    }

    checks.append(TrainerReadinessCheck(title: "Game process", status: .passed, detail: "PRAGMATA.exe detected by trainer"))

    guard openOK else {
        checks.append(TrainerReadinessCheck(title: "Memory access", status: .failed, detail: "OpenProcess failed"))
        checks.append(TrainerReadinessCheck(title: "Apply targets", status: .pending, detail: "Memory access is required before scanning targets"))
        return TrainerReadinessReport(state: .failed("Memory access failed"), checks: checks)
    }

    checks.append(TrainerReadinessCheck(title: "Memory access", status: .passed, detail: "open_process=ok"))

    if ammoReady && lunaReady {
        checks.append(TrainerReadinessCheck(title: "Apply targets", status: .passed, detail: "Ammo and Luna Filament targets found"))
        return TrainerReadinessReport(state: .applyReady, checks: checks)
    }

    let missing = [ammoReady ? nil : "ammo", lunaReady ? nil : "Luna Filament"].compactMap { $0 }.joined(separator: ", ")
    checks.append(TrainerReadinessCheck(title: "Apply targets", status: .failed, detail: "Missing targets: \(missing)"))
    return TrainerReadinessReport(state: .gameDetected, checks: checks)
}

private static func integerValue(named name: String, in output: String) -> Int {
    guard let range = output.range(of: "\(name)=") else { return 0 }
    let tail = output[range.upperBound...]
    let digits = tail.prefix { $0.isNumber }
    return Int(digits) ?? 0
}
```

- [ ] **Step 4: Run parser tests and verify GREEN**

Run:

```bash
swift test --filter TrainerCoreTests/testReadinessClassifies
```

Expected: all parser classification tests pass.

- [ ] **Step 5: Run all core tests**

Run:

```bash
swift test
```

Expected: all tests pass.

- [ ] **Step 6: Commit Task 2**

Run:

```bash
git add Sources/PragmataTrainerCore/TrainerCore.swift Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift
git commit -m "Classify trainer readiness probe output"
```

Expected: commit contains parser tests and implementation only.

## Task 3: Add apply/restore command sequencing tests and implementation

**Files:**
- Modify: `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
- Modify after RED: `Sources/PragmataTrainerCore/TrainerCore.swift`

- [ ] **Step 1: Write failing tests for command sequencing**

Append these tests inside `TrainerCoreTests` before `makeTrainerToolRoot`:

```swift
func testApplyPlanReturnsNoWriteCommandsUnlessReadinessIsApplyReady() {
    let report = TrainerReadinessReport(state: .gameDetected, checks: [])

    XCTAssertEqual(TrainerActionPlan.applyCommands(paths: .defaults, readiness: report), [])
}

func testApplyPlanRunsAmmoThenLunaWhenReady() {
    let report = TrainerReadinessReport(state: .applyReady, checks: [])

    let commands = TrainerActionPlan.applyCommands(paths: .defaults, readiness: report)

    XCTAssertEqual(commands.count, 2)
    XCTAssertEqual(commands[0], TrainerAction.applyInfiniteAmmo.command(paths: .defaults))
    XCTAssertEqual(commands[1], TrainerAction.patchLunaFilament.command(paths: .defaults))
}

func testRestorePlanRunsLunaThenAmmo() {
    let commands = TrainerActionPlan.restoreCommands(paths: .defaults)

    XCTAssertEqual(commands.count, 2)
    XCTAssertEqual(commands[0], TrainerAction.restoreLunaFilament.command(paths: .defaults))
    XCTAssertEqual(commands[1], TrainerAction.restoreAmmo.command(paths: .defaults))
}
```

- [ ] **Step 2: Run tests and verify RED**

Run:

```bash
swift test --filter TrainerCoreTests/testApplyPlan
```

Expected: compile failure because `TrainerActionPlan` does not exist.

- [ ] **Step 3: Add minimal command planner**

Add this code in `Sources/PragmataTrainerCore/TrainerCore.swift` before `public enum TrainerAction`:

```swift
public enum TrainerActionPlan {
    public static func readinessProbeCommands(paths: TrainerPaths) -> [TrainerCommand] {
        [
            TrainerAction.scanAmmo.command(paths: paths),
            TrainerAction.scanLunaFilament.command(paths: paths)
        ]
    }

    public static func applyCommands(paths: TrainerPaths, readiness: TrainerReadinessReport) -> [TrainerCommand] {
        guard readiness.state == .applyReady else { return [] }
        return [
            TrainerAction.applyInfiniteAmmo.command(paths: paths),
            TrainerAction.patchLunaFilament.command(paths: paths)
        ]
    }

    public static func restoreCommands(paths: TrainerPaths) -> [TrainerCommand] {
        [
            TrainerAction.restoreLunaFilament.command(paths: paths),
            TrainerAction.restoreAmmo.command(paths: paths)
        ]
    }
}
```

- [ ] **Step 4: Run sequencing tests and verify GREEN**

Run:

```bash
swift test --filter TrainerCoreTests/testApplyPlan
swift test --filter TrainerCoreTests/testRestorePlan
```

Expected: apply/restore plan tests pass.

- [ ] **Step 5: Commit Task 3**

Run:

```bash
git add Sources/PragmataTrainerCore/TrainerCore.swift Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift
git commit -m "Add safe trainer action plans"
```

Expected: commit contains command sequence helpers and tests.

## Task 4: Convert AppKit executable to a normal window app

**Files:**
- Modify: `Sources/PragmataTrainerMenuBar/main.swift`

- [ ] **Step 1: Preserve the existing runner and settings helpers**

Before editing, identify reusable parts:

```bash
grep -n "private struct ProcessRunResult\|private enum TrainerProcessRunner\|chooseWine\|chooseGameFolder\|setBottleName\|openLastLog\|openGameFolder" Sources/PragmataTrainerMenuBar/main.swift
```

Expected: keep `ProcessRunResult`, `TrainerProcessRunner`, and path/settings helper logic; remove `NSStatusItem` menu assembly.

- [ ] **Step 2: Replace status item state with window controls**

In `AppDelegate`, replace status item fields with these fields:

```swift
private var paths = TrainerPaths.liveDefaults()
private var window: NSWindow?
private let statusLabel = NSTextField(labelWithString: "상태: 준비 상태 확인 필요")
private let checklistStack = NSStackView()
private let refreshButton = NSButton(title: "준비 상태 확인", target: nil, action: nil)
private let applyButton = NSButton(title: "값 적용…", target: nil, action: nil)
private let restoreButton = NSButton(title: "값 원복…", target: nil, action: nil)
private let logButton = NSButton(title: "마지막 로그 열기", target: nil, action: nil)
private let settingsButton = NSButton(title: "설정…", target: nil, action: nil)
private var currentReport = TrainerReadinessReport.setup(paths: TrainerPaths.liveDefaults())
private var isRunningAction = false
```

- [ ] **Step 3: Build a single window in `applicationDidFinishLaunching`**

Replace menu-bar launch setup with:

```swift
func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
    buildWindow()
    render(report: currentReport)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
}
```

Add this method:

```swift
private func buildWindow() {
    let root = NSStackView()
    root.orientation = .vertical
    root.spacing = 14
    root.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

    let title = NSTextField(labelWithString: "PRAGMATA Trainer")
    title.font = .boldSystemFont(ofSize: 22)

    checklistStack.orientation = .vertical
    checklistStack.spacing = 6

    let primaryRow = NSStackView(views: [refreshButton, applyButton, restoreButton])
    primaryRow.orientation = .horizontal
    primaryRow.spacing = 8

    let secondaryRow = NSStackView(views: [logButton, settingsButton])
    secondaryRow.orientation = .horizontal
    secondaryRow.spacing = 8

    refreshButton.target = self
    refreshButton.action = #selector(refreshReadiness)
    applyButton.target = self
    applyButton.action = #selector(applyValues)
    restoreButton.target = self
    restoreButton.action = #selector(restoreValues)
    logButton.target = self
    logButton.action = #selector(openLastLog)
    settingsButton.target = self
    settingsButton.action = #selector(openSettings)

    root.addArrangedSubview(title)
    root.addArrangedSubview(statusLabel)
    root.addArrangedSubview(checklistStack)
    root.addArrangedSubview(primaryRow)
    root.addArrangedSubview(secondaryRow)

    let hosting = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 360))
    hosting.addSubview(root)
    root.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
        root.leadingAnchor.constraint(equalTo: hosting.leadingAnchor),
        root.trailingAnchor.constraint(equalTo: hosting.trailingAnchor),
        root.topAnchor.constraint(equalTo: hosting.topAnchor),
        root.bottomAnchor.constraint(lessThanOrEqualTo: hosting.bottomAnchor)
    ])

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 560, height: 360),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = "PRAGMATA Trainer"
    window.contentView = hosting
    window.center()
    self.window = window
}
```

- [ ] **Step 4: Add report rendering**

Add this method:

```swift
private func render(report: TrainerReadinessReport) {
    currentReport = report
    statusLabel.stringValue = "상태: \(stateTitle(report.state))"
    checklistStack.arrangedSubviews.forEach { view in
        checklistStack.removeArrangedSubview(view)
        view.removeFromSuperview()
    }
    for check in report.checks {
        let mark: String
        switch check.status {
        case .passed: mark = "✓"
        case .failed: mark = "✕"
        case .pending: mark = "•"
        }
        let label = NSTextField(labelWithString: "\(mark) \(check.title): \(check.detail)")
        label.lineBreakMode = .byTruncatingMiddle
        checklistStack.addArrangedSubview(label)
    }
    applyButton.isEnabled = !isRunningAction && report.state == .applyReady
    restoreButton.isEnabled = !isRunningAction
    refreshButton.isEnabled = !isRunningAction
}

private func stateTitle(_ state: TrainerReadinessState) -> String {
    switch state {
    case .needsSetup: return "설정 필요"
    case .gameNotRunning: return "게임 미실행"
    case .gameDetected: return "게임 감지됨, 적용 대상 확인 필요"
    case .applyReady: return "적용 가능"
    case .failed(let message): return "실패 - \(message)"
    }
}
```

- [ ] **Step 5: Extend process results with full output**

Change `ProcessRunResult` in `Sources/PragmataTrainerMenuBar/main.swift` to keep both full output and preview:

```swift
private struct ProcessRunResult: Sendable {
    let exitCode: Int32
    let logURL: URL
    let output: String
    let outputPreview: String

    var succeeded: Bool { exitCode == 0 }
}
```

Change the `return ProcessRunResult(...)` call in `TrainerProcessRunner.runSync` to:

```swift
return ProcessRunResult(
    exitCode: exitCode,
    logURL: command.captureLog,
    output: capturedOutput,
    outputPreview: Self.preview(capturedOutput)
)
```

- [ ] **Step 6: Add readiness refresh flow**

Add this method:

```swift
@objc private func refreshReadiness() {
    paths = TrainerPaths.liveDefaults()
    let setup = TrainerReadinessReport.setup(paths: paths)
    guard setup.state != .needsSetup else {
        render(report: setup)
        return
    }

    isRunningAction = true
    render(report: TrainerReadinessReport(state: .gameDetected, checks: setup.checks, logURL: nil))

    Task { [weak self] in
        guard let self else { return }
        let ammo = await TrainerProcessRunner.run(TrainerAction.scanAmmo.command(paths: self.paths), actionTitle: TrainerAction.scanAmmo.title)
        let luna = await TrainerProcessRunner.run(TrainerAction.scanLunaFilament.command(paths: self.paths), actionTitle: TrainerAction.scanLunaFilament.title)
        let report = TrainerReadinessReport.classifyProbeOutputs(
            setupReport: setup,
            ammoOutput: ammo.output,
            lunaOutput: luna.output
        )
        self.isRunningAction = false
        self.render(report: report)
    }
}
```

- [ ] **Step 7: Add apply and restore button flows**

Add these methods:

```swift
@objc private func applyValues() {
    let commands = TrainerActionPlan.applyCommands(paths: paths, readiness: currentReport)
    guard !commands.isEmpty else {
        showError(title: "아직 적용할 수 없습니다", message: "먼저 준비 상태 확인을 실행하세요.")
        return
    }
    let alert = NSAlert()
    alert.messageText = "값을 적용할까요?"
    alert.informativeText = "탄약과 루나 필라멘트 값을 적용합니다. 강화 부품은 아직 포함하지 않습니다."
    alert.addButton(withTitle: "적용")
    alert.addButton(withTitle: "취소")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    runCommandSequence(commands, title: "값 적용")
}

@objc private func restoreValues() {
    let alert = NSAlert()
    alert.messageText = "값을 원복할까요?"
    alert.informativeText = "루나 필라멘트와 탄약 값을 가능한 범위에서 원복합니다."
    alert.addButton(withTitle: "원복")
    alert.addButton(withTitle: "취소")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    runCommandSequence(TrainerActionPlan.restoreCommands(paths: paths), title: "값 원복")
}

private func runCommandSequence(_ commands: [TrainerCommand], title: String) {
    isRunningAction = true
    render(report: currentReport)
    Task { [weak self] in
        guard let self else { return }
        var lastResult: ProcessRunResult?
        for command in commands {
            let result = await TrainerProcessRunner.run(command, actionTitle: title)
            lastResult = result
            if !result.succeeded { break }
        }
        self.isRunningAction = false
        self.render(report: TrainerReadinessReport.setup(paths: self.paths))
        if let lastResult {
            self.showResultAlert(title: title, result: lastResult)
        }
    }
}
```

- [ ] **Step 8: Move settings into a settings dialog**

Replace menu-only setting entry points with one `openSettings` method:

```swift
@objc private func openSettings() {
    let alert = NSAlert()
    alert.messageText = "설정"
    alert.informativeText = "필요한 설정 작업을 선택하세요."
    alert.addButton(withTitle: "자동 탐색")
    alert.addButton(withTitle: "PRAGMATA 폴더")
    alert.addButton(withTitle: "CrossOver wine")
    alert.addButton(withTitle: "취소")
    let response = alert.runModal()
    if response == .alertFirstButtonReturn {
        reloadAutoDetectedPaths()
    } else if response == .alertSecondButtonReturn {
        chooseGameFolder()
    } else if response == .alertThirdButtonReturn {
        chooseWine()
    }
}
```

Keep existing `chooseWine`, `chooseGameFolder`, `setBottleName`, installer helpers, `openConfigLocation`, and `resetConfig` methods available for later expansion, but do not expose all of them on the main screen.

- [ ] **Step 9: Build and run compile check**

Run:

```bash
swift build
```

Expected: build succeeds. Fix AppKit selector or concurrency compile errors without adding new behavior.

- [ ] **Step 10: Commit Task 4**

Run:

```bash
git add Sources/PragmataTrainerMenuBar/main.swift
git commit -m "Convert trainer UI to normal app window"
```

Expected: commit contains UI conversion only.

## Task 5: Convert bundle generation from menu-bar app to normal app

**Files:**
- Modify: `script/build_and_run.sh`

- [ ] **Step 1: Remove `LSUIElement` from generated plist**

Delete this block from the heredoc in `script/build_and_run.sh`:

```xml
  <key>LSUIElement</key>
  <true/>
```

Keep `CFBundlePackageType` as `APPL` and `NSPrincipalClass` as `NSApplication`.

- [ ] **Step 2: Add verify check that plist has no LSUIElement key**

Inside the `--verify|verify)` branch after `pgrep -x "$APP_NAME" >/dev/null`, add:

```bash
if /usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$INFO_PLIST" >/dev/null 2>&1; then
  echo "LSUIElement should not be present for the normal app" >&2
  exit 3
fi
```

- [ ] **Step 3: Run build script verification**

Run:

```bash
./script/build_and_run.sh --verify
```

Expected:

```text
PragmataTrainerMenuBar launched: /Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/dist/PragmataTrainerMenuBar.app
```

and no `LSUIElement should not be present` error.

- [ ] **Step 4: Commit Task 5**

Run:

```bash
git add script/build_and_run.sh
git commit -m "Build trainer as normal macOS app"
```

Expected: commit contains build script plist change only.

## Task 6: Update documentation

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Replace menu-bar wording with normal app workflow**

Update the README title/intro to say:

```markdown
# PRAGMATA Trainer

Small macOS window app for PRAGMATA trainer tools on **CrossOver + Steam**.
The repository includes the Windows trainer sources, binaries, symbols, and manifest under `TrainerTools/win_mem_probe`.
```

- [ ] **Step 2: Replace usage section**

Replace the existing menu usage text with:

```markdown
## Usage

1. Start PRAGMATA through CrossOver/Steam first.
2. Launch this app.
3. Click `준비 상태 확인`.
4. Wait for the app to show one of these states:
   - `설정 필요`: fix paths in `설정…`.
   - `게임 미실행`: launch PRAGMATA and enter title/gameplay.
   - `게임 감지됨, 적용 대상 확인 필요`: enter gameplay/inventory and run the check again.
   - `적용 가능`: `값 적용…` is enabled.
5. Click `값 적용…` to apply ammo and Luna Filament values.
6. Use `값 원복…` to restore supported values.
```

- [ ] **Step 3: Document excluded upgrade-part behavior**

Add this note near the feature list:

```markdown
> 강화 부품 is not included in the default apply flow. Its current value `1` produces too many memory candidates and had a prior false-candidate write, so it stays out until a stable changed-value scan confirms the address structure.
```

- [ ] **Step 4: Run a documentation sanity check**

Run:

```bash
grep -n "menu bar\|메뉴바\|LSUIElement" README.md || true
```

Expected: no stale instructions that describe the app as a menu-bar-only app.

- [ ] **Step 5: Commit Task 6**

Run:

```bash
git add README.md
git commit -m "Document trainer normal app workflow"
```

Expected: README commit only.

## Task 7: Final verification

**Files:**
- No new source files unless a previous task required a small split.

- [ ] **Step 1: Run all tests**

Run:

```bash
swift test
```

Expected: all tests pass.

- [ ] **Step 2: Build app**

Run:

```bash
swift build
```

Expected: build succeeds.

- [ ] **Step 3: Verify app bundle launch**

Run:

```bash
./script/build_and_run.sh --verify
```

Expected: app launches from `dist/PragmataTrainerMenuBar.app` and generated `Info.plist` has no `LSUIElement` key.

- [ ] **Step 4: Verify bundled trainer tools exist**

Run:

```bash
test -f dist/PragmataTrainerMenuBar.app/Contents/Resources/TrainerTools/win_mem_probe/pragmata_win_trainer.exe
test -f dist/PragmataTrainerMenuBar.app/Contents/Resources/TrainerTools/win_mem_probe/pragmata_luna_patch.exe
test -f dist/PragmataTrainerMenuBar.app/Contents/Resources/TrainerTools/win_mem_probe/pragmata_resource_probe.exe
```

Expected: all `test -f` commands exit 0.

- [ ] **Step 5: Inspect git status**

Run:

```bash
git status --short --branch
```

Expected: only intentional changes remain. If any generated file appears, remove it only if it was created by this execution.

- [ ] **Step 6: Commit any final small fix if needed**

If the final verification only required changes to the build script, run:

```bash
git add script/build_and_run.sh
git commit -m "Verify trainer normal app launch"
```

If the final verification only required changes to the app UI, run:

```bash
git add Sources/PragmataTrainerMenuBar/main.swift
git commit -m "Verify trainer normal app launch"
```

Expected: no unrelated files are included.

## Self-review checklist

- Spec coverage: tasks cover normal app conversion, readiness display, C+A apply flow, settings hiding, no 강화 부품 default apply, build-script `LSUIElement` removal, and README update.
- Placeholder scan: the plan avoids unresolved placeholder language and every code-changing step names concrete files and commands.
- Type consistency: `TrainerReadinessReport`, `TrainerReadinessCheck`, `TrainerReadinessState`, `TrainerActionPlan`, and existing `TrainerAction` names are consistent across tests and implementation steps.
