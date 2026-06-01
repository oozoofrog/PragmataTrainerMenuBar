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
}
