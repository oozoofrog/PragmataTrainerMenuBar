import XCTest
@testable import PragmataTrainerCore

final class TrainerCoreTests: XCTestCase {
    func testDefaultPathsPointAtTrainerArtifacts() {
        let paths = TrainerPaths.defaults

        XCTAssertTrue(paths.trainer.path.hasSuffix("pragmata_win_trainer.exe"))
        XCTAssertTrue(paths.lunaPatch.path.hasSuffix("pragmata_luna_patch.exe"))
        XCTAssertTrue(paths.resourceProbe.path.hasSuffix("pragmata_resource_probe.exe"))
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

        XCTAssertEqual(report.state, .gameNotRunning)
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
        XCTAssertTrue(report.checks.contains { $0.title == "Game process" && $0.status == .failed })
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
        XCTAssertTrue(report.checks.contains { $0.title == "Memory access" && $0.status == .passed })
        XCTAssertTrue(report.checks.contains { $0.title == "Apply targets" && $0.status == .failed })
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
        XCTAssertTrue(report.checks.contains { $0.title == "Apply targets" && $0.status == .passed })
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
        XCTAssertTrue(report.checks.contains { $0.title == "Apply targets" && $0.status == .passed })
    }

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
        return root
    }
}
