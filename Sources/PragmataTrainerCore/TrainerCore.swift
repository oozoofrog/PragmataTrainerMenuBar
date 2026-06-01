import Foundation

public struct TrainerCommand: Equatable, Sendable {
    public let executable: URL
    public let arguments: [String]
    public let workingDirectory: URL?
    public let captureLog: URL

    public init(executable: URL, arguments: [String], workingDirectory: URL?, captureLog: URL) {
        self.executable = executable
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.captureLog = captureLog
    }
}

public struct PathDiagnostic: Equatable, Sendable {
    public let label: String
    public let url: URL
    public let exists: Bool

    public init(label: String, url: URL, exists: Bool) {
        self.label = label
        self.url = url
        self.exists = exists
    }
}

public struct TrainerPaths: Equatable, Sendable {
    public let wine: URL
    public let bottleName: String
    public let trainer: URL
    public let lunaPatch: URL
    public let resourceProbe: URL
    public let gameRoot: URL
    public let applyScript: URL
    public let restoreScript: URL
    public let menubarLastLog: URL

    public init(
        wine: URL,
        bottleName: String,
        trainer: URL,
        lunaPatch: URL,
        resourceProbe: URL,
        gameRoot: URL,
        applyScript: URL,
        restoreScript: URL,
        menubarLastLog: URL
    ) {
        self.wine = wine
        self.bottleName = bottleName
        self.trainer = trainer
        self.lunaPatch = lunaPatch
        self.resourceProbe = resourceProbe
        self.gameRoot = gameRoot
        self.applyScript = applyScript
        self.restoreScript = restoreScript
        self.menubarLastLog = menubarLastLog
    }

    public static let defaults: TrainerPaths = makeDefaults()

    public static func makeDefaults(resourceRoot: URL? = Bundle.main.resourceURL) -> TrainerPaths {
        let steamRoot = URL(fileURLWithPath: "/Volumes/eyedisk/Bottles/Steam", isDirectory: true)
        let gameRoot = steamRoot.appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps/common/PRAGMATA", isDirectory: true)
        let externalProbeRoot = steamRoot.appendingPathComponent("_codex_mod_analysis_current/win_mem_probe", isDirectory: true)
        let bundledProbeRoot = resourceRoot?.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true)
        let probeRoot = bundledProbeRoot.flatMap { containsRequiredTrainerTools($0) ? $0 : nil } ?? externalProbeRoot
        return TrainerPaths(
            wine: URL(fileURLWithPath: "/Volumes/eyedisk/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine"),
            bottleName: "Steam",
            trainer: probeRoot.appendingPathComponent("pragmata_win_trainer.exe"),
            lunaPatch: probeRoot.appendingPathComponent("pragmata_luna_patch.exe"),
            resourceProbe: probeRoot.appendingPathComponent("pragmata_resource_probe.exe"),
            gameRoot: gameRoot,
            applyScript: gameRoot.appendingPathComponent("_codex_apply_pragmata_trainer.command"),
            restoreScript: gameRoot.appendingPathComponent("_codex_restore_pragmata_trainer.command"),
            menubarLastLog: gameRoot.appendingPathComponent("_codex_pragmata_menubar_last.log")
        )
    }

    private static func containsRequiredTrainerTools(_ root: URL) -> Bool {
        let required = [
            "pragmata_win_trainer.exe",
            "pragmata_luna_patch.exe",
            "pragmata_resource_probe.exe"
        ]
        return required.allSatisfy { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
    }

    public var candidateLogs: [URL] {
        [
            menubarLastLog,
            gameRoot.appendingPathComponent("_codex_pragmata_oneclick_apply.log"),
            gameRoot.appendingPathComponent("_codex_pragmata_oneclick_restore.log"),
            gameRoot.appendingPathComponent("_codex_pragmata_luna_patch_9999.txt"),
            gameRoot.appendingPathComponent("_codex_pragmata_luna_patch_app.log"),
            gameRoot.appendingPathComponent("_codex_pragmata_resource_pairs_nonzero_app.log")
        ]
    }

    public var diagnostics: [PathDiagnostic] {
        [
            PathDiagnostic(label: "CrossOver wine", url: wine, exists: fileExists(wine)),
            PathDiagnostic(label: "PRAGMATA game folder", url: gameRoot, exists: fileExists(gameRoot)),
            PathDiagnostic(label: "Ammo trainer", url: trainer, exists: fileExists(trainer)),
            PathDiagnostic(label: "Luna filament patcher", url: lunaPatch, exists: fileExists(lunaPatch)),
            PathDiagnostic(label: "Resource probe", url: resourceProbe, exists: fileExists(resourceProbe)),
            PathDiagnostic(label: "Apply script", url: applyScript, exists: fileExists(applyScript)),
            PathDiagnostic(label: "Restore script", url: restoreScript, exists: fileExists(restoreScript))
        ]
    }

    public func latestLog() -> URL? {
        Self.latestExistingLog(in: candidateLogs)
    }

    public static func latestExistingLog(in urls: [URL]) -> URL? {
        let existing = urls.compactMap { url -> (URL, Date)? in
            guard
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                let modified = attributes[.modificationDate] as? Date
            else { return nil }
            return (url, modified)
        }
        return existing.max { lhs, rhs in lhs.1 < rhs.1 }?.0
    }

    private func fileExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

public enum TrainerAction: String, CaseIterable, Identifiable, Sendable {
    case applyInfiniteAmmo
    case restoreAmmo
    case scanAmmo
    case patchLunaFilament
    case restoreLunaFilament
    case scanLunaFilament
    case scanResourcePairsNonzero

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .applyInfiniteAmmo:
            return "탄약 9999 적용"
        case .restoreAmmo:
            return "탄약 원복"
        case .scanAmmo:
            return "탄약 상태 스캔"
        case .patchLunaFilament:
            return "루나 필라멘트 9999 적용"
        case .restoreLunaFilament:
            return "루나 필라멘트 원복"
        case .scanLunaFilament:
            return "루나 필라멘트 스캔"
        case .scanResourcePairsNonzero:
            return "리소스 후보 스캔"
        }
    }

    public var isWriteAction: Bool {
        switch self {
        case .applyInfiniteAmmo, .restoreAmmo, .patchLunaFilament, .restoreLunaFilament:
            return true
        case .scanAmmo, .scanLunaFilament, .scanResourcePairsNonzero:
            return false
        }
    }

    public func command(paths: TrainerPaths) -> TrainerCommand {
        switch self {
        case .applyInfiniteAmmo:
            return wineCommand(executable: paths.trainer, arguments: ["--infinite-ammo"], paths: paths)
        case .restoreAmmo:
            return wineCommand(executable: paths.trainer, arguments: ["--restore-ammo"], paths: paths)
        case .scanAmmo:
            return wineCommand(executable: paths.trainer, arguments: ["--scan-ammo"], paths: paths)
        case .patchLunaFilament:
            return wineCommand(executable: paths.lunaPatch, arguments: ["--patch-luna-filament"], paths: paths)
        case .restoreLunaFilament:
            return wineCommand(executable: paths.lunaPatch, arguments: ["--restore-luna-filament"], paths: paths)
        case .scanLunaFilament:
            return wineCommand(executable: paths.lunaPatch, arguments: ["--scan-luna-filament"], paths: paths)
        case .scanResourcePairsNonzero:
            return wineCommand(executable: paths.resourceProbe, arguments: ["--scan-resource-pairs-nonzero"], paths: paths)
        }
    }

    private func wineCommand(executable: URL, arguments: [String], paths: TrainerPaths) -> TrainerCommand {
        TrainerCommand(
            executable: paths.wine,
            arguments: ["--bottle", paths.bottleName, "--", executable.path] + arguments,
            workingDirectory: paths.gameRoot,
            captureLog: paths.menubarLastLog
        )
    }
}
