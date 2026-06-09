import XCTest
@testable import PragmataTrainerCore

final class TrainerCoreTests: XCTestCase {
    func testDefaultPathsPointAtTrainerArtifacts() {
        let paths = TrainerPaths.defaults

        XCTAssertTrue(paths.trainer.path.hasSuffix("pragmata_win_trainer.exe"))
        XCTAssertTrue(paths.lunaPatch.path.hasSuffix("pragmata_luna_patch.exe"))
        XCTAssertTrue(paths.resourceProbe.path.hasSuffix("pragmata_resource_probe.exe"))
        XCTAssertTrue(paths.upgradePartProbe.path.hasSuffix("pragmata_upgrade_part_probe.exe"))
        XCTAssertTrue(paths.processProbe.path.hasSuffix("pragmata_win_mem_probe.exe"))
        XCTAssertTrue(paths.targetCacheURL.path.hasSuffix("target-address-cache.json"))
    }

    func testReadinessSetupStartsAsNotCheckedBeforeProcessScan() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let wine = temp.appendingPathComponent("wine")
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        try Data().write(to: wine)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam", lunaFilamentTarget: 123456)
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let report = TrainerReadinessReport.setup(paths: paths)

        XCTAssertEqual(report.state, .notChecked)
        XCTAssertTrue(report.checks.contains { $0.title == "게임 실행" && $0.status == .pending && $0.detail.contains("게임에 연결") })
    }

    func testConfigurationSummaryShowsUserFacingRuntimeValues() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let config = TrainerUserConfig(
            winePath: temp.appendingPathComponent("wine").path,
            bottleName: "Steam",
            lunaFilamentTarget: 123456,
            upgradePartTarget: 33
        )
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let summary = paths.configurationSummaryItems

        XCTAssertTrue(summary.contains(TrainerConfigurationSummaryItem(title: "Bottle", detail: "Steam")))
        XCTAssertTrue(summary.contains(TrainerConfigurationSummaryItem(title: "Luna 목표값", detail: "123456")))
        XCTAssertTrue(summary.contains(TrainerConfigurationSummaryItem(title: "강화 부품 목표값", detail: "33")))
        XCTAssertTrue(summary.contains(TrainerConfigurationSummaryItem(title: "Tools", detail: "Ready")))
    }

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

        XCTAssertEqual(rows.map(\.title), ["Wine", "Bottle", "Luna Target", "Upgrade Target", "Address Cache", "Log"])
        XCTAssertEqual(rows.map(\.actionTitle), ["선택", "변경", "수정", "수정", "초기화", "열기"])
        XCTAssertTrue(rows[0].detail.contains("wine"))
        XCTAssertEqual(rows[1].detail, "Steam")
        XCTAssertEqual(rows[2].detail, "22222")
        XCTAssertEqual(rows[3].detail, "33")
        XCTAssertEqual(rows[4].detail, "부분 cache · 실패 시 full scan")
    }

    func testMainPanelsKeepCheatsFixedAndSetupResizableForWinePathTruncation() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/PragmataTrainerMenuBar/main.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("detail.lineBreakMode = .byTruncatingMiddle"))
        XCTAssertTrue(source.contains("detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)"))
        XCTAssertTrue(source.contains("cheatPanel.widthAnchor.constraint(equalToConstant: 430).isActive = true"))
        XCTAssertTrue(source.contains("setupPanel.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true"))
        XCTAssertTrue(source.contains("setupPanel.setContentHuggingPriority(.defaultLow, for: .horizontal)"))
        XCTAssertTrue(source.contains("setupPanel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)"))
        XCTAssertFalse(source.contains("setupPanel.widthAnchor.constraint(equalToConstant:"))
        XCTAssertTrue(source.contains("stack.alignment = .width"))
    }

    func testCheatPanelPresentationPutsCheatActionsFirst() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "메모리 접근", status: .passed, detail: "메모리 접근 확인됨")
            ]
        )
        let paths = TrainerPaths.makeDefaults(userConfig: TrainerUserConfig(lunaFilamentTarget: 22222, upgradePartTarget: 33))

        let presentation = TrainerCheatPanelPresentation(paths: paths, report: report)

        XCTAssertEqual(presentation.cards.map(\.title), ["Ammo", "Luna Filament", "강화 부품"])
        XCTAssertEqual(presentation.cards.map(\.primaryActionTitle), ["Ammo 적용…", "Luna 적용…", "강화 부품 적용…"])
        XCTAssertEqual(presentation.cards[0].secondaryActionTitle, "원복")
        XCTAssertEqual(presentation.cards[1].badgeTitle, "Target 22222")
        XCTAssertEqual(presentation.cards[2].badgeTitle, "Target 33")
        XCTAssertEqual(presentation.cards.map(\.primaryAction), [.applyAmmo, .applyLunaFilament, .applyUpgradePart])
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

    func testConsolePresentationShowsOfflineHeroBeforeConnection() {
        let report = TrainerReadinessReport(state: .notChecked, checks: [])

        let presentation = TrainerConsolePresentation(report: report)

        XCTAssertEqual(presentation.title, "Setup first. Apply second.")
        XCTAssertEqual(presentation.detail, "필요한 설정을 확인한 뒤 게임 연결을 확인하세요. 적용은 각 버튼에서 별도로 실행합니다.")
        XCTAssertEqual(presentation.badgeTitle, "OFFLINE")
        XCTAssertEqual(presentation.badgeStyle, .offline)
    }

    func testConsolePresentationShowsReadyHeroWhenApplyTargetsAreFound() {
        let report = TrainerReadinessReport(state: .applyReady, checks: [])

        let presentation = TrainerConsolePresentation(report: report)

        XCTAssertEqual(presentation.title, "연결됨 — 개별 기능 사용 가능")
        XCTAssertEqual(presentation.detail, "Ammo와 Luna Filament 적용 위치가 각각 확인됐습니다.")
        XCTAssertEqual(presentation.badgeTitle, "READY")
        XCTAssertEqual(presentation.badgeStyle, .ready)
    }

    func testConsolePresentationShowsConnectedHeroAfterFastProbe() {
        let report = TrainerReadinessReport(state: .gameDetected, checks: [])

        let presentation = TrainerConsolePresentation(report: report)

        XCTAssertEqual(presentation.title, "연결됨 — 개별 적용 가능")
        XCTAssertEqual(presentation.detail, "각 적용 버튼이 대상 위치를 찾고 바로 적용합니다.")
        XCTAssertEqual(presentation.badgeTitle, "CONNECTED")
        XCTAssertEqual(presentation.badgeStyle, .ready)
    }

    func testConsolePresentationShowsScanningHeroWhenProgressIsVisible() {
        let report = TrainerReadinessReport(state: .notChecked, checks: [])

        let presentation = TrainerConsolePresentation(report: report, progressMessage: "게임 프로세스 확인 중…")

        XCTAssertEqual(presentation.title, "게임 프로세스 확인 중…")
        XCTAssertEqual(presentation.detail, "작업이 끝날 때까지 창을 열어 두세요.")
        XCTAssertEqual(presentation.badgeTitle, "SCANNING")
        XCTAssertEqual(presentation.badgeStyle, .scanning)
    }

    func testMenuPresentationShowsMenuBarActionsWithReadinessState() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "Ammo 적용 위치", status: .passed, detail: "Ammo 적용 위치 확인됨"),
                TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .failed, detail: "Luna Filament 적용 위치를 찾지 못했습니다")
            ]
        )

        let presentation = TrainerMenuPresentation(report: report, progressMessage: nil, isRunningAction: false)

        XCTAssertEqual(presentation.statusTitle, "CONNECTED")
        XCTAssertEqual(presentation.items.map(\.title), [
            "PRAGMATA Trainer 열기",
            "게임 연결 확인",
            "Ammo 적용…",
            "Luna 적용…",
            "강화 부품 적용…",
            "탄약 원복…",
            "설정…",
            "마지막 로그",
            "종료"
        ])
        XCTAssertEqual(presentation.items.first { $0.action == .applyAmmo }?.isEnabled, true)
        XCTAssertEqual(presentation.items.first { $0.action == .applyLunaFilament }?.isEnabled, false)
    }

    func testMenuPresentationDisablesActionsWhileRunning() {
        let report = TrainerReadinessReport(
            state: .applyReady,
            checks: [
                TrainerReadinessCheck(title: "Ammo 적용 위치", status: .passed, detail: "Ammo 적용 위치 확인됨"),
                TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .passed, detail: "Luna Filament 적용 위치 확인됨")
            ]
        )

        let presentation = TrainerMenuPresentation(report: report, progressMessage: "실행 중: Ammo 적용", isRunningAction: true)

        XCTAssertEqual(presentation.statusTitle, "SCANNING")
        XCTAssertFalse(presentation.items.first { $0.action == .checkReadiness }?.isEnabled ?? true)
        XCTAssertFalse(presentation.items.first { $0.action == .applyAmmo }?.isEnabled ?? true)
        XCTAssertFalse(presentation.items.first { $0.action == .applyLunaFilament }?.isEnabled ?? true)
        XCTAssertFalse(presentation.items.first { $0.action == .applyUpgradePart }?.isEnabled ?? true)
        XCTAssertFalse(presentation.items.first { $0.action == .restoreAmmo }?.isEnabled ?? true)
    }

    func testStatusItemPresentationUsesIconOnlyMenuBarItem() {
        let presentation = TrainerStatusItemPresentation.default

        XCTAssertNil(presentation.title)
        XCTAssertEqual(presentation.iconResourceName, "AppIcon")
        XCTAssertEqual(presentation.accessibilityLabel, "PRAGMATA Trainer")
        XCTAssertEqual(presentation.toolTip, "PRAGMATA Trainer")
    }

    func testApplyAmmoRunsBundledTrainerInsideConfiguredBottle() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let tools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let wine = temp.appendingPathComponent("wine")
        try Data().write(to: wine)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam")
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let command = TrainerAction.applyInfiniteAmmo.command(paths: paths)

        XCTAssertEqual(paths.trainerToolRoot, tools)
        XCTAssertEqual(command.executable, wine)
        XCTAssertEqual(command.arguments, ["--bottle", "Steam", "--", tools.appendingPathComponent("pragmata_win_trainer.exe").path, "--infinite-ammo"])
        XCTAssertNil(command.workingDirectory)
    }

    func testUpgradePartScanRunsBundledProbeInsideConfiguredBottleReadOnly() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let tools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let wine = temp.appendingPathComponent("wine")
        try Data().write(to: wine)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam")
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let command = TrainerAction.scanUpgradePart.command(paths: paths)

        XCTAssertEqual(command.executable, wine)
        XCTAssertEqual(command.arguments, ["--bottle", "Steam", "--", tools.appendingPathComponent("pragmata_upgrade_part_probe.exe").path, "--scan-upgrade-part"])
        XCTAssertNil(command.workingDirectory)
        XCTAssertFalse(TrainerAction.scanUpgradePart.isWriteAction)
    }

    func testUpgradePartPatchRunsBundledProbeInsideConfiguredBottleWithDefaultTarget() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let tools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let wine = temp.appendingPathComponent("wine")
        try Data().write(to: wine)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam")
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let command = TrainerAction.patchUpgradePart.command(paths: paths)

        XCTAssertEqual(paths.upgradePartTarget, 33)
        XCTAssertEqual(command.executable, wine)
        XCTAssertEqual(command.arguments, ["--bottle", "Steam", "--", tools.appendingPathComponent("pragmata_upgrade_part_probe.exe").path, "--patch-upgrade-part", "33"])
        XCTAssertNil(command.workingDirectory)
        XCTAssertTrue(TrainerAction.patchUpgradePart.isWriteAction)
    }

    func testUserConfigOverridesUpgradePartTargetWithoutCapping() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let config = TrainerUserConfig(winePath: temp.appendingPathComponent("wine").path, bottleName: "Steam", upgradePartTarget: 123456)

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        XCTAssertEqual(paths.upgradePartTarget, 123456)
    }

    func testLunaPatchRunsBundledPatcherInsideConfiguredBottleWithConfiguredTarget() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let tools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let wine = temp.appendingPathComponent("wine")
        try Data().write(to: wine)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam", lunaFilamentTarget: 123456)
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let command = TrainerAction.patchLunaFilament.command(paths: paths)

        XCTAssertEqual(command.executable, wine)
        XCTAssertEqual(command.arguments, ["--bottle", "Steam", "--", tools.appendingPathComponent("pragmata_luna_patch.exe").path, "--patch-luna-filament", "123456"])
        XCTAssertNil(command.workingDirectory)
    }

    func testApplyCommandsPassCachedAddressesWhenMemoryLayoutWasFoundBefore() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let tools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let wine = temp.appendingPathComponent("wine")
        try Data().write(to: wine)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam", lunaFilamentTarget: 22222)
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )
        let cache = TrainerMemoryAddressCache(
            ammoAddresses: [
                0x1000, 0x2000, 0x3000, 0x4000, 0x5000, 0x6000,
                0x7000, 0x8000, 0x9000, 0xa000, 0xb000
            ],
            lunaFilamentValueAddress: 0x12345678
        )

        let ammoCommand = TrainerAction.applyInfiniteAmmo.command(paths: paths, cache: cache)
        let lunaCommand = TrainerAction.patchLunaFilament.command(paths: paths, cache: cache)

        XCTAssertEqual(ammoCommand.arguments, [
            "--bottle", "Steam", "--", tools.appendingPathComponent("pragmata_win_trainer.exe").path,
            "--infinite-ammo",
            "--cached-ammo-addresses", "0x1000,0x2000,0x3000,0x4000,0x5000,0x6000,0x7000,0x8000,0x9000,0xa000,0xb000"
        ])
        XCTAssertEqual(lunaCommand.arguments, [
            "--bottle", "Steam", "--", tools.appendingPathComponent("pragmata_luna_patch.exe").path,
            "--patch-luna-filament", "22222",
            "--cached-luna-value-address", "0x12345678"
        ])
    }

    func testLunaPatchUsesDynamicLocatorAndCallerProvidedTarget() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let source = try String(
            contentsOf: root.appendingPathComponent("TrainerTools/win_mem_probe/pragmata_luna_patch.c"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("static const uint32_t LUNA_FILAMENT_HASH = 2227368435u;"))
        XCTAssertTrue(source.contains("--patch-luna-filament <target_value>"))
        XCTAssertTrue(source.contains("nonzero_candidates"))
        XCTAssertTrue(source.contains("target_value"))
        XCTAssertFalse(source.contains("static const int OLD_VALUE"))
        XCTAssertFalse(source.contains("static const int NEW_VALUE = 9999;"))
        XCTAssertFalse(source.contains("static const int RESTORE_VALUE"))
    }

    func testLunaPatchSupportsCachedValueAddressFastPath() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let source = try String(
            contentsOf: root.appendingPathComponent("TrainerTools/win_mem_probe/pragmata_luna_patch.c"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("--cached-luna-value-address"))
        XCTAssertTrue(source.contains("luna_cached_candidate"))
        XCTAssertTrue(source.contains("fast_path=cache"))
    }

    func testAmmoTrainerSupportsCachedAddressFastPath() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let source = try String(
            contentsOf: root.appendingPathComponent("TrainerTools/win_mem_probe/pragmata_win_trainer.c"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("--cached-ammo-addresses"))
        XCTAssertTrue(source.contains("ammo_cached_summary"))
        XCTAssertTrue(source.contains("fast_path=cache"))
    }

    func testDefaultsUseBundledTrainerToolsWhenPresent() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let bundledTools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            workingDirectory: temp
        )

        XCTAssertEqual(paths.trainerToolRoot, bundledTools)
        XCTAssertEqual(paths.trainer, bundledTools.appendingPathComponent("pragmata_win_trainer.exe"))
        XCTAssertEqual(paths.lunaPatch, bundledTools.appendingPathComponent("pragmata_luna_patch.exe"))
        XCTAssertEqual(paths.resourceProbe, bundledTools.appendingPathComponent("pragmata_resource_probe.exe"))
    }

    func testDefaultsIgnorePragmataGameRootAndInstalledTools() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let bundledTools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let gameRoot = temp.appendingPathComponent("PRAGMATA", isDirectory: true)
        let installedTools = try makeTrainerToolRoot(at: gameRoot.appendingPathComponent("pragmata_trainer_tools/win_mem_probe", isDirectory: true))
        let installedTrainer = installedTools.appendingPathComponent("pragmata_win_trainer.exe")

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: ["PRAGMATA_GAME_ROOT": gameRoot.path],
            workingDirectory: temp
        )

        XCTAssertEqual(paths.trainerToolRoot, bundledTools)
        XCTAssertEqual(paths.trainer, bundledTools.appendingPathComponent("pragmata_win_trainer.exe"))
        XCTAssertNotEqual(paths.trainer, installedTrainer)
    }

    func testDefaultsUseRepositoryTrainerToolsWhenBundleResourcesAreMissing() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let repoTools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: nil,
            homeDirectory: temp,
            environment: [:],
            workingDirectory: temp
        )

        XCTAssertEqual(paths.trainerToolRoot, repoTools)
        XCTAssertEqual(paths.trainer, repoTools.appendingPathComponent("pragmata_win_trainer.exe"))
    }


    func testDefaultsAutoDetectCrossOverWineWhenConfigIsMissing() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let crossoverApp = temp.appendingPathComponent("Applications/CrossOver.app", isDirectory: true)
        let wine = crossoverApp.appendingPathComponent("Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine")
        try FileManager.default.createDirectory(at: wine.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: wine)

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            crossoverAppCandidates: [crossoverApp],
            workingDirectory: temp
        )

        XCTAssertEqual(paths.wine, wine)
    }

    func testSavedWinePathOverridesAutoDetectedWine() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let crossoverApp = temp.appendingPathComponent("Applications/CrossOver.app", isDirectory: true)
        let detectedWine = crossoverApp.appendingPathComponent("Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine")
        try FileManager.default.createDirectory(at: detectedWine.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: detectedWine)
        let savedWine = temp.appendingPathComponent("saved-wine")
        try Data().write(to: savedWine)
        let config = TrainerUserConfig(winePath: savedWine.path, bottleName: "Steam")

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            crossoverAppCandidates: [crossoverApp],
            userConfig: config,
            workingDirectory: temp
        )

        XCTAssertEqual(paths.wine, savedWine)
    }

    func testUserConfigOverridesWineBottleAndLunaTarget() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let tools = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        let wine = temp.appendingPathComponent("custom-wine")
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "CustomBottle", lunaFilamentTarget: 234567)

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        XCTAssertEqual(paths.wine, wine)
        XCTAssertEqual(paths.bottleName, "CustomBottle")
        XCTAssertEqual(paths.lunaFilamentTarget, 234567)
        XCTAssertEqual(paths.trainerToolRoot, tools)
    }

    func testDefaultLunaTargetPreservesPreviousInitialValueWithoutCapping() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            workingDirectory: temp
        )

        XCTAssertEqual(paths.lunaFilamentTarget, 9999)
    }

    func testLastLogAlwaysUsesApplicationSupport() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            workingDirectory: temp
        )

        XCTAssertEqual(
            paths.menubarLastLog,
            temp.appendingPathComponent("Library/Application Support/PragmataTrainerMenuBar/_codex_pragmata_menubar_last.log")
        )
    }

    func testReadinessDoesNotRequirePragmataFolder() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let wine = temp.appendingPathComponent("wine")
        _ = try makeTrainerToolRoot(at: temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true))
        try Data().write(to: wine)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "Steam")
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let report = TrainerReadinessReport.setup(paths: paths)

        XCTAssertEqual(report.state, .notChecked)
        XCTAssertTrue(report.checks.contains { $0.title == "CrossOver wine" && $0.status == .passed })
        XCTAssertTrue(report.checks.contains { $0.title == "Bottle" && $0.status == .passed })
        XCTAssertTrue(report.checks.contains { $0.title == "Trainer tools" && $0.status == .passed })
        XCTAssertFalse(report.checks.contains { $0.title == "PRAGMATA folder" })
    }

    func testReadinessNeedsSetupWhenWineOrToolsAreMissing() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let missingWine = temp.appendingPathComponent("missing-wine")
        let config = TrainerUserConfig(winePath: missingWine.path, bottleName: "Steam")
        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            userConfig: config,
            workingDirectory: temp
        )

        let report = TrainerReadinessReport.setup(paths: paths)

        XCTAssertEqual(report.state, .needsSetup)
        XCTAssertTrue(report.checks.contains { $0.title == "CrossOver wine" && $0.status == .failed })
        XCTAssertTrue(report.checks.contains { $0.title == "Trainer tools" && $0.status == .failed })
        XCTAssertFalse(report.checks.contains { $0.title == "PRAGMATA folder" })
    }

    func testReadinessClassifiesMissingProcessOutputAsGameNotRunning() {
        let setup = TrainerReadinessReport(
            state: .gameNotRunning,
            checks: [
                TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
                TrainerReadinessCheck(title: "Bottle", status: .passed, detail: "Steam"),
                TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
            ]
        )

        let report = TrainerReadinessReport.classifyProbeOutputs(
            setupReport: setup,
            ammoOutput: "pid=0\n",
            lunaOutput: "pid=0\n"
        )

        XCTAssertEqual(report.state, .gameNotRunning)
        XCTAssertTrue(report.checks.contains { $0.title == "게임 실행" && $0.status == .failed })
    }

    func testReadinessProbePlanUsesFastConnectionProbeOnly() {
        let commands = TrainerActionPlan.readinessProbeCommands(paths: .defaults)

        XCTAssertEqual(commands, [TrainerAction.probeProcess.command(paths: .defaults)])
    }

    func testConnectionProbeEnablesIndividualApplyWithoutTargetScan() {
        let setup = TrainerReadinessReport(
            state: .notChecked,
            checks: [
                TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
                TrainerReadinessCheck(title: "Bottle", status: .passed, detail: "Steam"),
                TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
            ]
        )

        let report = TrainerReadinessReport.classifyConnectionProbeOutput(
            setupReport: setup,
            output: "target=PRAGMATA.exe\npid=2088\nopen_process=ok gle=0\nread_0x140000000=ok got=64 gle=0\nis_mz=yes\n"
        )

        XCTAssertEqual(report.state, .gameDetected)
        XCTAssertTrue(report.checks.contains { $0.title == "메모리 접근" && $0.status == .passed })
        XCTAssertTrue(report.checks.contains { $0.title == "Ammo 적용 위치" && $0.status == .pending })
        XCTAssertTrue(report.checks.contains { $0.title == "Luna Filament 적용 위치" && $0.status == .pending })
        XCTAssertTrue(report.canAttemptAmmoApply)
        XCTAssertTrue(report.canAttemptLunaFilamentApply)
        XCTAssertFalse(report.canApplyAmmo)
        XCTAssertFalse(report.canApplyLunaFilament)
    }

    func testApplyPlansRunAfterConnectionProbeWithoutTargetScan() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "메모리 접근", status: .passed, detail: "메모리 접근 확인됨"),
                TrainerReadinessCheck(title: "Ammo 적용 위치", status: .pending, detail: "Ammo 적용 시 위치를 찾습니다"),
                TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .pending, detail: "Luna Filament 적용 시 위치를 찾습니다")
            ]
        )

        XCTAssertEqual(TrainerActionPlan.applyAmmoCommands(paths: .defaults, readiness: report), [TrainerAction.applyInfiniteAmmo.command(paths: .defaults)])
        XCTAssertEqual(TrainerActionPlan.applyLunaFilamentCommands(paths: .defaults, readiness: report), [TrainerAction.patchLunaFilament.command(paths: .defaults)])
    }

    func testApplyPlansUseCachedAddressesForFastRetry() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "메모리 접근", status: .passed, detail: "메모리 접근 확인됨")
            ]
        )
        let cache = TrainerMemoryAddressCache(
            ammoAddresses: [
                0x1000, 0x2000, 0x3000, 0x4000, 0x5000, 0x6000,
                0x7000, 0x8000, 0x9000, 0xa000, 0xb000
            ],
            lunaFilamentValueAddress: 0x12345678
        )

        XCTAssertEqual(
            TrainerActionPlan.applyAmmoCommands(paths: .defaults, readiness: report, cache: cache),
            [TrainerAction.applyInfiniteAmmo.command(paths: .defaults, cache: cache)]
        )
        XCTAssertEqual(
            TrainerActionPlan.applyLunaFilamentCommands(paths: .defaults, readiness: report, cache: cache),
            [TrainerAction.patchLunaFilament.command(paths: .defaults, cache: cache)]
        )
    }

    func testMemoryAddressCacheExtractsTargetsFromTrainerOutput() {
        let output = """
        ammo_pattern=ammo_00 count=20 orig=1 boosted=0 infinite=0 writes=1 fails=0 first_orig=0x1000 first_boosted=0x0 first_infinite=0x0
        ammo_pattern=ammo_01 count=8 orig=0 boosted=1 infinite=0 writes=1 fails=0 first_orig=0x0 first_boosted=0x2000 first_infinite=0x0
        ammo_pattern=ammo_02 count=20 orig=0 boosted=0 infinite=1 writes=0 fails=0 first_orig=0x0 first_boosted=0x0 first_infinite=0x3000
        luna_candidate hash_addr=0x12345674 value_addr=0x12345678 current_value=10354 context=...
        upgrade_part_candidate hash_addr=0x773243c0 value_addr=0x773243a4 current_value=1 signature=matched context=...
        """

        let cache = TrainerMemoryAddressCache.empty.merging(output: output)

        XCTAssertEqual(cache.ammoAddresses, [0x1000, 0x2000, 0x3000])
        XCTAssertEqual(cache.lunaFilamentValueAddress, 0x12345678)
        XCTAssertEqual(cache.upgradePartValueAddress, 0x773243a4)
        XCTAssertEqual(cache.upgradePartCurrentValue, 1)
    }

    func testUpgradePartScanPlanRunsAfterConnectionProbeWithoutWriting() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "메모리 접근", status: .passed, detail: "메모리 접근 확인됨")
            ]
        )

        XCTAssertEqual(
            TrainerActionPlan.scanUpgradePartCommands(paths: .defaults, readiness: report),
            [TrainerAction.scanUpgradePart.command(paths: .defaults)]
        )
    }

    func testUpgradePartProbeUsesSignatureReadOnlyLocator() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let source = try String(
            contentsOf: root.appendingPathComponent("TrainerTools/win_mem_probe/pragmata_upgrade_part_probe.c"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("static const uint32_t UPGRADE_PART_HASH = 701076331u;"))
        XCTAssertTrue(source.contains("static const int VALUE_OFFSET_INTS = -7;"))
        XCTAssertTrue(source.contains("--scan-upgrade-part"))
        XCTAssertTrue(source.contains("upgrade_part_candidate"))
        XCTAssertFalse(source.contains("--restore-upgrade-part"))
        XCTAssertFalse(source.contains("NEW_VALUE = 9999"))
    }

    func testUpgradePartProbeSupportsGuardedPatchMode() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let source = try String(
            contentsOf: root.appendingPathComponent("TrainerTools/win_mem_probe/pragmata_upgrade_part_probe.c"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("--patch-upgrade-part <target_value>"))
        XCTAssertTrue(source.contains("WriteProcessMemory"))
        XCTAssertTrue(source.contains("candidate_count == 1"))
        XCTAssertTrue(source.contains("upgrade_part_patch_summary"))
        XCTAssertFalse(source.contains("NEW_VALUE = 9999"))
    }

    func testTrainerToolsDoNotShipUnsafeUpgradePartPatchers() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true)
        let filenames = try FileManager.default.contentsOfDirectory(atPath: root.path)

        XCTAssertFalse(filenames.contains { $0.hasPrefix("pragmata_upgrade_part_patch") })
    }

    func testMemoryAddressCacheReplacesStaleAmmoCacheAfterFallbackFullScan() {
        let oldCache = TrainerMemoryAddressCache(
            ammoAddresses: [
                0x1000, 0x2000, 0x3000, 0x4000, 0x5000, 0x6000,
                0x7000, 0x8000, 0x9000, 0xa000, 0xb000
            ],
            lunaFilamentValueAddress: nil
        )
        let fallbackOutput = """
        ammo_cached_target addr=0x1000 valid=no
        ammo_cached_fallback reason=cache_miss
        ammo_pattern=ammo_00 count=20 orig=1 boosted=0 infinite=0 writes=1 fails=0 first_orig=0x11000 first_boosted=0x0 first_infinite=0x0
        ammo_pattern=ammo_01 count=8 orig=1 boosted=0 infinite=0 writes=1 fails=0 first_orig=0x12000 first_boosted=0x0 first_infinite=0x0
        """

        let cache = oldCache.merging(output: fallbackOutput)

        XCTAssertEqual(cache.ammoAddresses, [0x11000, 0x12000])
    }

    func testMemoryAddressCacheStoreRoundTripsSmallInternalCache() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let url = temp.appendingPathComponent("target-address-cache.json")
        let cache = TrainerMemoryAddressCache(ammoAddresses: [0x1000, 0x2000], lunaFilamentValueAddress: 0x12345678)

        try TrainerMemoryAddressCacheStore.save(cache, to: url)
        let loaded = TrainerMemoryAddressCacheStore.load(from: url)

        XCTAssertEqual(loaded, cache)
    }

    func testReadinessClassifiesOpenProcessOkWithoutTargetsAsGameDetected() {
        let setup = TrainerReadinessReport(
            state: .gameNotRunning,
            checks: [
                TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
                TrainerReadinessCheck(title: "Bottle", status: .passed, detail: "Steam"),
                TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
            ]
        )

        let report = TrainerReadinessReport.classifyProbeOutputs(
            setupReport: setup,
            ammoOutput: "pid=2088\nopen_process=ok gle=0\nammo_summary regions=1 readable=1 scanned_mb_approx=1 original_matches=0 boosted_matches=0 infinite_matches=0 writes=0 write_failures=0\n",
            lunaOutput: "pid=2088\nopen_process=ok gle=0\nluna_patch_summary regions=1 readable=1 scanned_mb_approx=1 direct_old=0 direct_new=0 writes=0 fails=0 old_value=10150 new_value=9999 restore_value=10150\n"
        )

        XCTAssertEqual(report.state, .gameDetected)
        XCTAssertTrue(report.checks.contains { $0.title == "메모리 접근" && $0.status == .passed })
        XCTAssertTrue(report.checks.contains { $0.title == "Ammo 적용 위치" && $0.status == .failed })
        XCTAssertTrue(report.checks.contains { $0.title == "Luna Filament 적용 위치" && $0.status == .failed })
    }

    func testReadinessClassifiesAmmoAndLunaTargetsAsApplyReady() {
        let setup = TrainerReadinessReport(
            state: .gameNotRunning,
            checks: [
                TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
                TrainerReadinessCheck(title: "Bottle", status: .passed, detail: "Steam"),
                TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
            ]
        )

        let report = TrainerReadinessReport.classifyProbeOutputs(
            setupReport: setup,
            ammoOutput: "pid=2088\nopen_process=ok gle=0\nammo_summary regions=10 readable=5 scanned_mb_approx=50 original_matches=11 boosted_matches=0 infinite_matches=0 writes=0 write_failures=0\n",
            lunaOutput: "pid=2088\nopen_process=ok gle=0\ndirect_pair old hash_addr=0x1 value_addr=0x5 value=10150\nluna_patch_summary regions=10 readable=5 scanned_mb_approx=50 direct_old=1 direct_new=0 writes=0 fails=0 old_value=10150 new_value=9999 restore_value=10150\n"
        )

        XCTAssertEqual(report.state, .applyReady)
        XCTAssertTrue(report.canApplyAmmo)
        XCTAssertTrue(report.canApplyLunaFilament)
    }

    func testReadinessClassifiesDynamicLunaCandidateAsApplyReady() {
        let setup = TrainerReadinessReport(
            state: .gameNotRunning,
            checks: [
                TrainerReadinessCheck(title: "CrossOver wine", status: .passed, detail: "/wine"),
                TrainerReadinessCheck(title: "Bottle", status: .passed, detail: "Steam"),
                TrainerReadinessCheck(title: "Trainer tools", status: .passed, detail: "/tools")
            ]
        )

        let report = TrainerReadinessReport.classifyProbeOutputs(
            setupReport: setup,
            ammoOutput: "pid=2088\nopen_process=ok gle=0\nammo_summary regions=10 readable=5 scanned_mb_approx=50 original_matches=11 boosted_matches=0 infinite_matches=0 writes=0 write_failures=0\n",
            lunaOutput: "pid=2088\nopen_process=ok gle=0\nluna_candidate hash_addr=0x1 value_addr=0x5 current_value=10354\nluna_scan_summary regions=10 readable=5 scanned_mb_approx=50 candidates=2 nonzero_candidates=1 writes=0 fails=0 target_value=unset\n"
        )

        XCTAssertEqual(report.state, .applyReady)
        XCTAssertTrue(report.canApplyAmmo)
        XCTAssertTrue(report.canApplyLunaFilament)
    }

    func testIndividualApplyPlansReturnNoWriteCommandsUnlessTargetIsReady() {
        let report = TrainerReadinessReport(state: .gameDetected, checks: [])

        XCTAssertEqual(TrainerActionPlan.applyAmmoCommands(paths: .defaults, readiness: report), [])
        XCTAssertEqual(TrainerActionPlan.applyLunaFilamentCommands(paths: .defaults, readiness: report), [])
    }

    func testUpgradePartApplyPlanRunsAfterConnectionProbe() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "메모리 접근", status: .passed, detail: "메모리 접근 확인됨")
            ]
        )

        XCTAssertEqual(
            TrainerActionPlan.applyUpgradePartCommands(paths: .defaults, readiness: report),
            [TrainerAction.patchUpgradePart.command(paths: .defaults)]
        )
    }

    func testAmmoApplyPlanRunsWhenOnlyAmmoTargetIsReady() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "Ammo 적용 위치", status: .passed, detail: "Ammo 적용 위치 확인됨"),
                TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .failed, detail: "Luna Filament 적용 위치를 찾지 못했습니다")
            ]
        )

        let commands = TrainerActionPlan.applyAmmoCommands(paths: .defaults, readiness: report)

        XCTAssertEqual(commands, [TrainerAction.applyInfiniteAmmo.command(paths: .defaults)])
        XCTAssertEqual(TrainerActionPlan.applyLunaFilamentCommands(paths: .defaults, readiness: report), [])
    }

    func testLunaApplyPlanRunsWhenOnlyLunaTargetIsReady() {
        let report = TrainerReadinessReport(
            state: .gameDetected,
            checks: [
                TrainerReadinessCheck(title: "Ammo 적용 위치", status: .failed, detail: "Ammo 적용 위치를 찾지 못했습니다"),
                TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .passed, detail: "Luna Filament 적용 위치 확인됨")
            ]
        )

        let commands = TrainerActionPlan.applyLunaFilamentCommands(paths: .defaults, readiness: report)

        XCTAssertEqual(commands, [TrainerAction.patchLunaFilament.command(paths: .defaults)])
        XCTAssertEqual(TrainerActionPlan.applyAmmoCommands(paths: .defaults, readiness: report), [])
    }

    func testIndividualApplyPlansRunIndependentlyWhenBothTargetsAreReady() {
        let report = TrainerReadinessReport(
            state: .applyReady,
            checks: [
                TrainerReadinessCheck(title: "Ammo 적용 위치", status: .passed, detail: "Ammo 적용 위치 확인됨"),
                TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .passed, detail: "Luna Filament 적용 위치 확인됨")
            ]
        )

        XCTAssertEqual(TrainerActionPlan.applyAmmoCommands(paths: .defaults, readiness: report), [TrainerAction.applyInfiniteAmmo.command(paths: .defaults)])
        XCTAssertEqual(TrainerActionPlan.applyLunaFilamentCommands(paths: .defaults, readiness: report), [TrainerAction.patchLunaFilament.command(paths: .defaults)])
    }

    func testRestorePlanRunsAmmoOnlyBecauseLunaHasNoFixedBaseline() {
        let commands = TrainerActionPlan.restoreCommands(paths: .defaults)

        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands[0], TrainerAction.restoreAmmo.command(paths: .defaults))
    }

    private func makeTrainerToolRoot(at root: URL) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("pragmata_win_trainer.exe"))
        try Data().write(to: root.appendingPathComponent("pragmata_luna_patch.exe"))
        try Data().write(to: root.appendingPathComponent("pragmata_resource_probe.exe"))
        try Data().write(to: root.appendingPathComponent("pragmata_upgrade_part_probe.exe"))
        try Data().write(to: root.appendingPathComponent("pragmata_win_mem_probe.exe"))
        return root
    }
}
