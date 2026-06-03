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
        let bottleOK = !paths.bottleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let toolsOK = fileExists(paths.trainer) && fileExists(paths.lunaPatch) && fileExists(paths.resourceProbe)
        let checks = [
            TrainerReadinessCheck(title: "CrossOver wine", status: wineOK ? .passed : .failed, detail: paths.wine.path),
            TrainerReadinessCheck(title: "Bottle", status: bottleOK ? .passed : .failed, detail: paths.bottleName),
            TrainerReadinessCheck(title: "Trainer tools", status: toolsOK ? .passed : .failed, detail: paths.trainerToolRoot.path),
            TrainerReadinessCheck(title: "Game process", status: .pending, detail: "Run readiness check to detect PRAGMATA.exe"),
            TrainerReadinessCheck(title: "Memory access", status: .pending, detail: "Run readiness check to verify OpenProcess"),
            TrainerReadinessCheck(title: "Apply targets", status: .pending, detail: "Run readiness check to scan ammo and Luna Filament")
        ]
        return TrainerReadinessReport(state: (wineOK && bottleOK && toolsOK) ? .gameNotRunning : .needsSetup, checks: checks)
    }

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
            || Self.integerValue(named: "nonzero_candidates", in: lunaOutput) > 0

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
}

public let defaultLunaFilamentTarget = 9999

public struct TrainerUserConfig: Codable, Equatable, Sendable {
    public var winePath: String?
    public var bottleName: String?
    public var lunaFilamentTarget: Int?

    public init(winePath: String? = nil, bottleName: String? = nil, lunaFilamentTarget: Int? = nil) {
        self.winePath = winePath?.nilIfEmpty
        self.bottleName = bottleName?.nilIfEmpty
        self.lunaFilamentTarget = lunaFilamentTarget.flatMap { $0 >= 0 ? $0 : nil }
    }
}

public enum TrainerConfigStore {
    public static func defaultConfigURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory
            .appendingPathComponent("Library/Application Support/PragmataTrainerMenuBar", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    public static func load(from url: URL = defaultConfigURL()) -> TrainerUserConfig? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TrainerUserConfig.self, from: data)
    }

    public static func save(_ config: TrainerUserConfig, to url: URL = defaultConfigURL()) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder.sortedPrettyPrinted.encode(config)
        try data.write(to: url, options: .atomic)
    }

    public static func reset(at url: URL = defaultConfigURL()) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

public struct TrainerPaths: Equatable, Sendable {
    public let wine: URL
    public let bottleName: String
    public let trainerToolRoot: URL
    public let trainer: URL
    public let lunaPatch: URL
    public let resourceProbe: URL
    public let lunaFilamentTarget: Int
    public let menubarLastLog: URL
    public let configURL: URL

    public init(
        wine: URL,
        bottleName: String,
        trainerToolRoot: URL,
        trainer: URL,
        lunaPatch: URL,
        resourceProbe: URL,
        lunaFilamentTarget: Int,
        menubarLastLog: URL,
        configURL: URL
    ) {
        self.wine = wine
        self.bottleName = bottleName
        self.trainerToolRoot = trainerToolRoot
        self.trainer = trainer
        self.lunaPatch = lunaPatch
        self.resourceProbe = resourceProbe
        self.lunaFilamentTarget = lunaFilamentTarget
        self.menubarLastLog = menubarLastLog
        self.configURL = configURL
    }

    public static let defaults: TrainerPaths = makeDefaults()

    public static func liveDefaults() -> TrainerPaths {
        makeDefaults(userConfig: TrainerConfigStore.load())
    }

    public static func makeDefaults(
        resourceRoot: URL? = Bundle.main.resourceURL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        crossoverAppCandidates: [URL]? = nil,
        userConfig: TrainerUserConfig? = nil,
        workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    ) -> TrainerPaths {
        let configURL = TrainerConfigStore.defaultConfigURL(homeDirectory: homeDirectory)
        let bottleName = userConfig?.bottleName
            ?? environment["PRAGMATA_CROSSOVER_BOTTLE"]?.nilIfEmpty
            ?? "Steam"
        let lunaFilamentTarget = userConfig?.lunaFilamentTarget ?? defaultLunaFilamentTarget
        let trainerToolRoot = findTrainerToolRoot(resourceRoot: resourceRoot, workingDirectory: workingDirectory)
        let wine = userConfig?.winePath.map { URL(fileURLWithPath: $0) }
            ?? environment["PRAGMATA_CROSSOVER_WINE"]?.nilIfEmpty.map { URL(fileURLWithPath: $0) }
            ?? findWine(homeDirectory: homeDirectory, environment: environment, crossoverAppCandidates: crossoverAppCandidates)
        let log = appSupportDirectory(homeDirectory: homeDirectory).appendingPathComponent("_codex_pragmata_menubar_last.log")

        return TrainerPaths(
            wine: wine,
            bottleName: bottleName,
            trainerToolRoot: trainerToolRoot,
            trainer: trainerToolRoot.appendingPathComponent("pragmata_win_trainer.exe"),
            lunaPatch: trainerToolRoot.appendingPathComponent("pragmata_luna_patch.exe"),
            resourceProbe: trainerToolRoot.appendingPathComponent("pragmata_resource_probe.exe"),
            lunaFilamentTarget: lunaFilamentTarget,
            menubarLastLog: log,
            configURL: configURL
        )
    }

    public var candidateLogs: [URL] {
        [menubarLastLog]
    }

    public var diagnostics: [PathDiagnostic] {
        [
            PathDiagnostic(label: "CrossOver wine", url: wine, exists: fileExists(wine)),
            PathDiagnostic(label: "Trainer tools", url: trainerToolRoot, exists: containsRequiredTrainerTools(trainerToolRoot)),
            PathDiagnostic(label: "Ammo trainer", url: trainer, exists: fileExists(trainer)),
            PathDiagnostic(label: "Luna filament patcher", url: lunaPatch, exists: fileExists(lunaPatch)),
            PathDiagnostic(label: "Resource probe", url: resourceProbe, exists: fileExists(resourceProbe)),
            PathDiagnostic(label: "Config file", url: configURL, exists: fileExists(configURL))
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

    private static func findTrainerToolRoot(resourceRoot: URL?, workingDirectory: URL) -> URL {
        let candidates: [URL?] = [
            resourceRoot?.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true),
            workingDirectory.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true)
        ]
        for candidate in candidates.compactMap({ $0 }) {
            if containsRequiredTrainerTools(candidate) {
                return candidate
            }
        }
        return resourceRoot?.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true)
            ?? workingDirectory.appendingPathComponent("TrainerTools/win_mem_probe", isDirectory: true)
    }

    private static func defaultWine() -> URL {
        URL(fileURLWithPath: "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine")
    }

    private static func findWine(homeDirectory: URL, environment: [String: String], crossoverAppCandidates: [URL]?) -> URL {
        let candidates = crossoverAppCandidates ?? defaultCrossOverAppCandidates(homeDirectory: homeDirectory, environment: environment)
        for app in candidates {
            let wine = wineURL(forCrossOverApp: app)
            if FileManager.default.fileExists(atPath: wine.path) {
                return wine
            }
        }
        return defaultWine()
    }

    private static func wineURL(forCrossOverApp app: URL) -> URL {
        app.appendingPathComponent("Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine")
    }

    private static func defaultCrossOverAppCandidates(homeDirectory: URL, environment: [String: String]) -> [URL] {
        var candidates: [URL] = []
        if let appPath = environment["PRAGMATA_CROSSOVER_APP"]?.nilIfEmpty {
            candidates.append(URL(fileURLWithPath: appPath, isDirectory: true))
        }
        candidates.append(URL(fileURLWithPath: "/Applications/CrossOver.app", isDirectory: true))
        candidates.append(homeDirectory.appendingPathComponent("Applications/CrossOver.app", isDirectory: true))
        candidates.append(contentsOf: volumeChildren(named: "Applications/CrossOver.app"))
        return uniqueURLs(candidates)
    }

    private static func volumeChildren(named relativePath: String) -> [URL] {
        let volumes = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(at: volumes, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return []
        }
        return entries.map { $0.appendingPathComponent(relativePath, isDirectory: true) }
    }

    private static func appSupportDirectory(homeDirectory: URL) -> URL {
        homeDirectory.appendingPathComponent("Library/Application Support/PragmataTrainerMenuBar", isDirectory: true)
    }

    private static func uniqueURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted {
                result.append(url)
            }
        }
        return result
    }
}

private let requiredTrainerToolNames = [
    "pragmata_win_trainer.exe",
    "pragmata_luna_patch.exe",
    "pragmata_resource_probe.exe"
]

private func containsRequiredTrainerTools(_ root: URL) -> Bool {
    requiredTrainerToolNames.allSatisfy {
        FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
    }
}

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
            TrainerAction.restoreAmmo.command(paths: paths)
        ]
    }
}

public enum TrainerAction: String, CaseIterable, Identifiable, Sendable {
    case applyInfiniteAmmo
    case restoreAmmo
    case scanAmmo
    case patchLunaFilament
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
            return "루나 필라멘트 적용"
        case .scanLunaFilament:
            return "루나 필라멘트 스캔"
        case .scanResourcePairsNonzero:
            return "리소스 후보 스캔"
        }
    }

    public var isWriteAction: Bool {
        switch self {
        case .applyInfiniteAmmo, .restoreAmmo, .patchLunaFilament:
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
            return wineCommand(executable: paths.lunaPatch, arguments: ["--patch-luna-filament", String(paths.lunaFilamentTarget)], paths: paths)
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
            workingDirectory: nil,
            captureLog: paths.menubarLastLog
        )
    }
}

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension JSONEncoder {
    static var sortedPrettyPrinted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
