# Bauhaus Settings Matrix UI Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the summary-card trainer window with a practical Settings Matrix UI where Wine, Bottle, Luna Target, and Address Cache are visible and directly actionable.

**Architecture:** Keep the SwiftPM/AppKit structure. Add small testable presentation models to `TrainerCore.swift`, then update `main.swift` to render matrix rows and grouped Connection/Apply sections. Use direct row actions for Wine, Bottle, Luna Target, and Address Cache so each setting can be changed independently.

**Tech Stack:** SwiftPM, AppKit, XCTest, existing `script/build_and_run.sh`, Windows helper binaries already present in `TrainerTools/win_mem_probe`.

---

## File Structure

- Modify `Sources/PragmataTrainerCore/TrainerCore.swift`
  - Add settings matrix row/action presentation types.
  - Add address cache summary presentation.
  - Keep existing readiness and command behavior unchanged.

- Modify `Sources/PragmataTrainerMenuBar/main.swift`
  - Replace the current `summaryStack` card area with a matrix row stack.
  - Replace the current single action bar with grouped Connection and Apply sections.
  - Add row-level action buttons for Wine, Bottle, Luna Target, and Address Cache.
  - Add cache reset confirmation and persistence.

- Modify `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
  - Add tests for settings matrix row labels/details/actions.
  - Add tests for cache summary states.
  - Update UI copy tests for the Settings Matrix header if needed.

- Modify `README.md`
  - Update UI usage text to describe the Settings Matrix.

- Do not commit or track `.superpowers/` brainstorming files.

---

### Task 1: Add Settings Matrix Presentation Model

**Files:**
- Modify: `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`
- Modify: `Sources/PragmataTrainerCore/TrainerCore.swift`

- [ ] **Step 1: Write failing tests for settings rows**

Add these tests to `TrainerCoreTests` near the existing configuration summary tests:

```swift
func testSettingsMatrixRowsExposeRequiredRuntimeValues() throws {
    let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
    let wine = temp.appendingPathComponent("CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine")
    let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam", lunaFilamentTarget: 22222)
    let paths = TrainerPaths.makeDefaults(
        resourceRoot: temp,
        homeDirectory: temp,
        environment: [:],
        userConfig: config,
        workingDirectory: temp
    )
    let cache = TrainerMemoryAddressCache(ammoAddresses: [0x1000, 0x2000], lunaFilamentValueAddress: 0x12345678)

    let rows = TrainerSettingsMatrixPresentation(paths: paths, cache: cache).rows

    XCTAssertEqual(rows.map(\.title), ["Wine", "Bottle", "Luna Target", "Address Cache"])
    XCTAssertEqual(rows.map(\.actionTitle), ["선택", "변경", "수정", "초기화"])
    XCTAssertTrue(rows[0].detail.contains("wine"))
    XCTAssertEqual(rows[1].detail, "Steam")
    XCTAssertEqual(rows[2].detail, "22222")
    XCTAssertEqual(rows[3].detail, "부분 cache · 실패 시 full scan")
}

func testAddressCacheSummaryStatesForSettingsMatrix() {
    XCTAssertEqual(TrainerMemoryAddressCache.empty.summaryTitle, "없음 · 첫 적용 시 full scan")
    XCTAssertEqual(
        TrainerMemoryAddressCache(ammoAddresses: [0x1000], lunaFilamentValueAddress: nil).summaryTitle,
        "부분 cache · 실패 시 full scan"
    )
    XCTAssertEqual(
        TrainerMemoryAddressCache(ammoAddresses: [], lunaFilamentValueAddress: 0x12345678).summaryTitle,
        "Luna cached · 재검증 후 사용"
    )
    XCTAssertEqual(
        TrainerMemoryAddressCache(
            ammoAddresses: [
                0x1000, 0x2000, 0x3000, 0x4000, 0x5000, 0x6000,
                0x7000, 0x8000, 0x9000, 0xa000, 0xb000
            ],
            lunaFilamentValueAddress: 0x12345678
        ).summaryTitle,
        "Ammo/Luna cached · 재검증 후 사용"
    )
}
```

- [ ] **Step 2: Run tests and verify RED**

Run:

```bash
swift test --filter TrainerCoreTests.testSettingsMatrixRowsExposeRequiredRuntimeValues --filter TrainerCoreTests.testAddressCacheSummaryStatesForSettingsMatrix
```

Expected: compile failure because `TrainerSettingsMatrixPresentation`, row types, and `summaryTitle` do not exist.

- [ ] **Step 3: Implement minimal presentation types**

In `Sources/PragmataTrainerCore/TrainerCore.swift`, add below `TrainerConfigurationSummaryItem`:

```swift
public enum TrainerSettingsMatrixAction: Equatable, Sendable {
    case chooseWine
    case editBottle
    case editLunaTarget
    case resetAddressCache
}

public struct TrainerSettingsMatrixRow: Equatable, Sendable {
    public let title: String
    public let detail: String
    public let actionTitle: String
    public let action: TrainerSettingsMatrixAction

    public init(title: String, detail: String, actionTitle: String, action: TrainerSettingsMatrixAction) {
        self.title = title
        self.detail = detail
        self.actionTitle = actionTitle
        self.action = action
    }
}

public struct TrainerSettingsMatrixPresentation: Equatable, Sendable {
    public let rows: [TrainerSettingsMatrixRow]

    public init(paths: TrainerPaths, cache: TrainerMemoryAddressCache) {
        self.rows = [
            TrainerSettingsMatrixRow(title: "Wine", detail: paths.wine.path, actionTitle: "선택", action: .chooseWine),
            TrainerSettingsMatrixRow(title: "Bottle", detail: paths.bottleName, actionTitle: "변경", action: .editBottle),
            TrainerSettingsMatrixRow(title: "Luna Target", detail: String(paths.lunaFilamentTarget), actionTitle: "수정", action: .editLunaTarget),
            TrainerSettingsMatrixRow(title: "Address Cache", detail: cache.summaryTitle, actionTitle: "초기화", action: .resetAddressCache)
        ]
    }
}
```

Add this computed property inside `TrainerMemoryAddressCache`:

```swift
public var summaryTitle: String {
    switch (hasCompleteAmmoCache, lunaFilamentValueAddress != nil, ammoAddresses.isEmpty) {
    case (true, true, _):
        return "Ammo/Luna cached · 재검증 후 사용"
    case (true, false, _):
        return "Ammo cached · 재검증 후 사용"
    case (false, true, true):
        return "Luna cached · 재검증 후 사용"
    case (false, true, false):
        return "부분 cache · 실패 시 full scan"
    case (false, false, true):
        return "없음 · 첫 적용 시 full scan"
    case (false, false, false):
        return "부분 cache · 실패 시 full scan"
    }
}
```

- [ ] **Step 4: Run tests and verify GREEN**

Run:

```bash
swift test --filter TrainerCoreTests.testSettingsMatrixRowsExposeRequiredRuntimeValues --filter TrainerCoreTests.testAddressCacheSummaryStatesForSettingsMatrix
```

Expected: both tests pass.

---

### Task 2: Replace Summary Cards with Settings Matrix UI

**Files:**
- Modify: `Sources/PragmataTrainerMenuBar/main.swift`

- [ ] **Step 1: Rename the summary stack property**

Change:

```swift
private let summaryStack = NSStackView()
```

to:

```swift
private let settingsMatrixStack = NSStackView()
```

Update all references in `buildWindow()` and `render(report:)` from `summaryStack` to `settingsMatrixStack`.

- [ ] **Step 2: Increase window size for matrix layout**

In `buildWindow()`, change the initial and minimum sizes:

```swift
contentRect: NSRect(x: 0, y: 0, width: 760, height: 430)
```

and:

```swift
window.minSize = NSSize(width: 720, height: 400)
```

- [ ] **Step 3: Configure matrix stack**

Replace the old summary stack setup:

```swift
settingsMatrixStack.orientation = .horizontal
settingsMatrixStack.alignment = .top
settingsMatrixStack.distribution = .fillEqually
settingsMatrixStack.spacing = 10
```

with:

```swift
settingsMatrixStack.orientation = .vertical
settingsMatrixStack.alignment = .leading
settingsMatrixStack.distribution = .fill
settingsMatrixStack.spacing = 0
```

- [ ] **Step 4: Replace summary card builder with matrix row builder**

Remove or stop using `summaryCard(for:)`.

Add this method to `AppDelegate`:

```swift
private func settingsMatrixRow(for row: TrainerSettingsMatrixRow) -> NSView {
    let title = NSTextField(labelWithString: row.title)
    title.font = .boldSystemFont(ofSize: 11)
    title.textColor = .secondaryLabelColor
    title.setContentCompressionResistancePriority(.required, for: .horizontal)

    let detail = NSTextField(labelWithString: row.detail)
    detail.font = .systemFont(ofSize: 13, weight: .semibold)
    detail.lineBreakMode = .byTruncatingMiddle
    detail.maximumNumberOfLines = 1

    let button = NSButton(title: row.actionTitle, target: nil, action: nil)
    button.bezelStyle = .rounded
    button.controlSize = .regular
    button.widthAnchor.constraint(equalToConstant: 74).isActive = true

    let stack = NSStackView(views: [title, detail, button])
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 12
    stack.edgeInsets = NSEdgeInsets(top: 9, left: 12, bottom: 9, right: 12)

    title.widthAnchor.constraint(equalToConstant: 108).isActive = true
    detail.setContentHuggingPriority(.defaultLow, for: .horizontal)

    let container = NSView()
    container.translatesAutoresizingMaskIntoConstraints = false
    container.wantsLayer = true
    container.layer?.backgroundColor = cgColor(.controlBackgroundColor)
    container.layer?.borderColor = cgColor(.separatorColor)
    container.layer?.borderWidth = 1
    container.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        stack.topAnchor.constraint(equalTo: container.topAnchor),
        stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
    ])
    return container
}
```

The selector helper is added in Task 3 so this task remains a compile-safe UI-only slice.

- [ ] **Step 5: Render matrix rows**

In `render(report:)`, replace:

```swift
for item in paths.configurationSummaryItems {
    settingsMatrixStack.addArrangedSubview(summaryCard(for: item))
}
```

with:

```swift
let matrix = TrainerSettingsMatrixPresentation(paths: paths, cache: targetCache)
for row in matrix.rows {
    let rowView = settingsMatrixRow(for: row)
    settingsMatrixStack.addArrangedSubview(rowView)
    rowView.widthAnchor.constraint(equalTo: settingsMatrixStack.widthAnchor).isActive = true
}
```

- [ ] **Step 6: Build check**

Run:

```bash
swift test --filter TrainerCoreTests.testSettingsMatrixRowsExposeRequiredRuntimeValues
```

Expected: pass and compile succeeds.

---

### Task 3: Add Row-Level Settings Actions and Cache Reset

**Files:**
- Modify: `Sources/PragmataTrainerMenuBar/main.swift`

- [ ] **Step 1: Add row action methods**

Add these methods to `AppDelegate` near `openSettings()`:

```swift
private func selector(for action: TrainerSettingsMatrixAction) -> Selector {
    switch action {
    case .chooseWine:
        return #selector(chooseWinePath)
    case .editBottle:
        return #selector(editBottleName)
    case .editLunaTarget:
        return #selector(editLunaTarget)
    case .resetAddressCache:
        return #selector(resetAddressCache)
    }
}
```

```swift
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

@objc private func resetAddressCache() {
    guard confirm(title: "Address Cache를 초기화할까요?", message: "다음 적용은 full scan으로 target을 다시 찾습니다.") else { return }
    targetCache = .empty
    try? TrainerMemoryAddressCacheStore.save(targetCache, to: paths.targetCacheURL)
    if let report = currentReadiness {
        render(report: report)
    }
}
```

These row actions are deliberately direct: Wine opens the file picker, Bottle edits only the bottle name, and Luna Target edits only the numeric target.

- [ ] **Step 2: Disable row actions while an operation is running**

In `settingsMatrixRow(for:)`, disable the row action button while `isRunningAction` is true:

```swift
button.isEnabled = !isRunningAction
```

- [ ] **Step 3: Update settings save path to refresh matrix**

Inside `openSettings()`, after saving config and updating `paths`, ensure render uses updated cache and paths:

```swift
paths = TrainerPaths.makeDefaults(userConfig: config)
targetCache = TrainerMemoryAddressCacheStore.load(from: paths.targetCacheURL)
render(report: TrainerReadinessReport.setup(paths: paths))
```

If those lines already exist in similar form, keep one copy only.

- [ ] **Step 4: Manual build check**

Run:

```bash
swift test --filter TrainerCoreTests.testMemoryAddressCacheStoreRoundTripsSmallInternalCache
```

Expected: pass.

---

### Task 4: Rebuild Header and Action Area Copy

**Files:**
- Modify: `Sources/PragmataTrainerMenuBar/main.swift`
- Modify: `Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift` if presentation copy changes

- [ ] **Step 1: Update static labels in AppKit**

Change the initial label defaults:

```swift
private let statusLabel = NSTextField(labelWithString: "Setup first. Apply second.")
private let statusDetailLabel = NSTextField(labelWithString: "필요한 정보만 확인하고, 각 기능은 별도 실행합니다.")
```

- [ ] **Step 2: Keep dynamic status but preserve setup/apply mental model**

In `TrainerConsolePresentation`, update `.notChecked` detail only if needed:

```swift
self.detail = "필요한 설정을 확인한 뒤 게임 연결을 확인하세요. 적용은 각 버튼에서 별도로 실행합니다."
```

Update the matching test `testConsolePresentationShowsOfflineHeroBeforeConnection` to expect the new detail.

- [ ] **Step 3: Group connection and apply sections visually**

Replace `makeActionBar()` body with a grouped layout:

```swift
private func makeActionBar() -> NSView {
    let connection = groupedActionSection(title: "Connection", detail: "PRAGMATA.exe · memory access", buttons: [checkButton])
    let apply = groupedActionSection(title: "Apply", detail: "개별 기능 실행", buttons: [applyAmmoButton, applyLunaButton, restoreButton])
    let utilities = groupedActionSection(title: "Utility", detail: "설정과 로그", buttons: [settingsButton, logButton])

    let stack = NSStackView(views: [connection, apply, utilities])
    stack.orientation = .horizontal
    stack.alignment = .top
    stack.distribution = .fill
    stack.spacing = 10

    connection.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
    apply.widthAnchor.constraint(greaterThanOrEqualToConstant: 310).isActive = true
    utilities.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true

    return paddedCard(stack, background: .controlBackgroundColor, cornerRadius: 14, insets: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
}
```

Add helper:

```swift
private func groupedActionSection(title: String, detail: String, buttons: [NSButton]) -> NSView {
    let titleLabel = NSTextField(labelWithString: title)
    titleLabel.font = .boldSystemFont(ofSize: 11)
    titleLabel.textColor = .secondaryLabelColor

    let detailLabel = NSTextField(labelWithString: detail)
    detailLabel.font = .systemFont(ofSize: 11)
    detailLabel.textColor = .secondaryLabelColor
    detailLabel.lineBreakMode = .byTruncatingTail

    let buttonRow = NSStackView(views: buttons)
    buttonRow.orientation = .horizontal
    buttonRow.alignment = .centerY
    buttonRow.spacing = 7

    let stack = NSStackView(views: [titleLabel, detailLabel, buttonRow])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 6
    return stack
}
```

- [ ] **Step 4: Run updated presentation tests**

Run:

```bash
swift test --filter TrainerCoreTests.testConsolePresentationShowsOfflineHeroBeforeConnection --filter TrainerCoreTests.testConsolePresentationShowsConnectedHeroAfterFastProbe
```

Expected: pass.

---

### Task 5: README Update and Local Artifact Hygiene

**Files:**
- Modify: `README.md`
- Modify: `.gitignore`

- [ ] **Step 1: Ignore brainstorming artifacts**

Append to `.gitignore` if missing:

```gitignore
.superpowers/
```

- [ ] **Step 2: Update README usage section**

In `README.md`, update the Usage section to describe:

```markdown
4. Review the Settings Matrix rows for `Wine`, `Bottle`, `Luna Target`, and `Address Cache`.
5. Use the row action buttons (`선택`, `변경`, `수정`, `초기화`) to correct only the setting that needs attention.
6. Click `게임 연결 확인` to verify the game process and memory access quickly. This does not scan apply locations or write values.
7. Use `Ammo 적용`, `Luna 적용`, or `탄약 원복` independently.
```

- [ ] **Step 3: Verify `.superpowers/` is untracked noise only**

Run:

```bash
git status --short
```

Expected: `.superpowers/` should not appear after `.gitignore` is updated.

---

### Task 6: Full Verification and Visual Proof

**Files:**
- No source edits expected unless verification exposes a bug.

- [ ] **Step 1: Run full verification**

Run:

```bash
bash -n script/build_and_run.sh
Tests/ScriptTests/build_and_run_install_args_test.sh
swift test
git diff --check
./script/build_and_run.sh --verify
```

Expected:

- script syntax passes
- script install test passes
- all Swift tests pass
- diff check passes
- app launches successfully

- [ ] **Step 2: Capture visual proof**

Run:

```bash
osascript -e 'tell application "PragmataTrainerMenuBar" to activate' >/dev/null 2>&1 || true
sleep 1
screencapture -x /tmp/pragmata-trainer-settings-matrix-ui.png
```

Expected: screenshot exists and shows the Settings Matrix rows.

- [ ] **Step 3: Stop verification app**

Run:

```bash
pkill -x PragmataTrainerMenuBar || true
```

Expected: no running verification app remains.

---

## Self-Review

Spec coverage:

- Header: Task 4
- Settings Matrix rows: Tasks 1 and 2
- Connection section: Task 4
- Apply section: Task 4
- Cache reset: Tasks 1 and 3
- README update: Task 5
- Visual/runtime proof: Task 6

Placeholder scan:

- No `TBD`, `TODO`, or undefined implementation placeholders are intentionally left.

Type consistency:

- `TrainerSettingsMatrixPresentation`, `TrainerSettingsMatrixRow`, `TrainerSettingsMatrixAction`, and `TrainerMemoryAddressCache.summaryTitle` are introduced in Task 1 and used in later tasks.
