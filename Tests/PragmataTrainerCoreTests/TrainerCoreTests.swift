import XCTest
@testable import PragmataTrainerCore

final class TrainerCoreTests: XCTestCase {
    func testDefaultPathsPointAtExistingTrainerArtifacts() {
        let paths = TrainerPaths.defaults

        XCTAssertTrue(paths.trainer.path.hasSuffix("pragmata_win_trainer.exe"))
        XCTAssertTrue(paths.lunaPatch.path.hasSuffix("pragmata_luna_patch.exe"))
        XCTAssertTrue(paths.gameRoot.path.hasSuffix("steamapps/common/PRAGMATA"))
    }

    func testApplyAmmoRunsTrainerDirectly() {
        let command = TrainerAction.applyInfiniteAmmo.command(paths: .defaults)

        XCTAssertEqual(command.executable, TrainerPaths.defaults.wine)
        XCTAssertEqual(command.arguments, ["--bottle", "Steam", "--", TrainerPaths.defaults.trainer.path, "--infinite-ammo"])
    }

    func testRestoreAmmoRunsTrainerDirectly() {
        let command = TrainerAction.restoreAmmo.command(paths: .defaults)

        XCTAssertEqual(command.executable, TrainerPaths.defaults.wine)
        XCTAssertEqual(command.arguments, ["--bottle", "Steam", "--", TrainerPaths.defaults.trainer.path, "--restore-ammo"])
    }

    func testLunaPatchRunsWineInsideSteamBottle() {
        let command = TrainerAction.patchLunaFilament.command(paths: .defaults)

        XCTAssertEqual(command.executable, TrainerPaths.defaults.wine)
        XCTAssertEqual(command.arguments, ["--bottle", "Steam", "--", TrainerPaths.defaults.lunaPatch.path, "--patch-luna-filament"])
    }


    func testDefaultsPreferBundledTrainerToolsWhenPresent() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        let winProbe = temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true)
        try FileManager.default.createDirectory(at: winProbe, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let bundledTrainer = winProbe.appendingPathComponent("pragmata_win_trainer.exe")
        let bundledLuna = winProbe.appendingPathComponent("pragmata_luna_patch.exe")
        let bundledProbe = winProbe.appendingPathComponent("pragmata_resource_probe.exe")
        try Data().write(to: bundledTrainer)
        try Data().write(to: bundledLuna)
        try Data().write(to: bundledProbe)

        let paths = TrainerPaths.makeDefaults(resourceRoot: temp)

        XCTAssertEqual(paths.trainer, bundledTrainer)
        XCTAssertEqual(paths.lunaPatch, bundledLuna)
        XCTAssertEqual(paths.resourceProbe, bundledProbe)
    }


    func testFindsCrossOverWineAndPragmataInProvidedBottleRoots() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let crossoverApp = temp.appendingPathComponent("Applications/CrossOver.app", isDirectory: true)
        let wine = crossoverApp.appendingPathComponent("Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine")
        try FileManager.default.createDirectory(at: wine.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: wine)

        let bottlesRoot = temp.appendingPathComponent("Bottles", isDirectory: true)
        let pragmata = bottlesRoot.appendingPathComponent("Steam/drive_c/Program Files (x86)/Steam/steamapps/common/PRAGMATA", isDirectory: true)
        try FileManager.default.createDirectory(at: pragmata, withIntermediateDirectories: true)

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            crossoverAppCandidates: [crossoverApp],
            bottleRoots: [bottlesRoot]
        )

        XCTAssertEqual(paths.wine, wine)
        XCTAssertEqual(paths.bottleName, "Steam")
        XCTAssertEqual(paths.gameRoot, pragmata)
        XCTAssertEqual(paths.menubarLastLog, pragmata.appendingPathComponent("_codex_pragmata_menubar_last.log"))
    }

    func testBottleEnvironmentOverrideSelectsNamedBottle() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let bottlesRoot = temp.appendingPathComponent("Bottles", isDirectory: true)
        let pragmata = bottlesRoot.appendingPathComponent("PRAGMATA-Steam/drive_c/Program Files/Steam/steamapps/common/PRAGMATA", isDirectory: true)
        try FileManager.default.createDirectory(at: pragmata, withIntermediateDirectories: true)

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: ["PRAGMATA_CROSSOVER_BOTTLE": "PRAGMATA-Steam"],
            crossoverAppCandidates: [],
            bottleRoots: [bottlesRoot]
        )

        XCTAssertEqual(paths.bottleName, "PRAGMATA-Steam")
        XCTAssertEqual(paths.gameRoot, pragmata)
    }

    func testUserConfigOverridesDiscoveredPaths() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let wine = temp.appendingPathComponent("custom-wine")
        let gameRoot = temp.appendingPathComponent("Custom/PRAGMATA", isDirectory: true)
        let config = TrainerUserConfig(winePath: wine.path, bottleName: "CustomBottle", gameRootPath: gameRoot.path)

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            crossoverAppCandidates: [],
            bottleRoots: [],
            userConfig: config
        )

        XCTAssertEqual(paths.wine, wine)
        XCTAssertEqual(paths.bottleName, "CustomBottle")
        XCTAssertEqual(paths.gameRoot, gameRoot)
    }

    func testMissingGameRootWritesLastLogToApplicationSupport() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: temp,
            homeDirectory: temp,
            environment: [:],
            crossoverAppCandidates: [],
            bottleRoots: []
        )

        XCTAssertTrue(paths.menubarLastLog.path.hasPrefix(temp.appendingPathComponent("Library/Application Support/PragmataTrainerMenuBar").path))
    }


    func testDefaultsUseRepositoryTrainerToolsWhenBundleResourcesAreMissing() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        let winProbe = temp.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true)
        try FileManager.default.createDirectory(at: winProbe, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let trainer = winProbe.appendingPathComponent("pragmata_win_trainer.exe")
        try Data().write(to: trainer)
        try Data().write(to: winProbe.appendingPathComponent("pragmata_luna_patch.exe"))
        try Data().write(to: winProbe.appendingPathComponent("pragmata_resource_probe.exe"))

        let paths = TrainerPaths.makeDefaults(
            resourceRoot: nil,
            homeDirectory: temp,
            environment: [:],
            crossoverAppCandidates: [],
            bottleRoots: [],
            workingDirectory: temp
        )

        XCTAssertEqual(paths.trainer, trainer)
    }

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
            userConfig: config,
            workingDirectory: temp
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

        XCTAssertEqual(paths.trainer.deletingLastPathComponent(), tools)
        let report = TrainerReadinessReport.setup(paths: paths)

        XCTAssertEqual(report.state, .gameNotRunning)
        XCTAssertTrue(report.checks.allSatisfy { $0.status == .passed || $0.status == .pending })
    }

    func testLatestLogPrefersNewestExistingLog() throws {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let old = temp.appendingPathComponent("old.log")
        let latest = temp.appendingPathComponent("latest.log")
        try "old".write(to: old, atomically: true, encoding: .utf8)
        sleep(1)
        try "latest".write(to: latest, atomically: true, encoding: .utf8)

        XCTAssertEqual(TrainerPaths.latestExistingLog(in: [old, latest]), latest)
    }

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

    private func makeTrainerToolRoot(at root: URL) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("pragmata_win_trainer.exe"))
        try Data().write(to: root.appendingPathComponent("pragmata_luna_patch.exe"))
        try Data().write(to: root.appendingPathComponent("pragmata_resource_probe.exe"))
        return root
    }
}
