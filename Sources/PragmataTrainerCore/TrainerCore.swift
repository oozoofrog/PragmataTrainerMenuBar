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
    case notChecked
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

    public var canApplyAmmo: Bool {
        checks.contains { $0.title == "Ammo 적용 위치" && $0.status == .passed }
    }

    public var canApplyLunaFilament: Bool {
        checks.contains { $0.title == "Luna Filament 적용 위치" && $0.status == .passed }
    }

    public var canAttemptAmmoApply: Bool {
        canApplyAmmo || hasMemoryAccess
    }

    public var canAttemptLunaFilamentApply: Bool {
        canApplyLunaFilament || hasMemoryAccess
    }

    public var canAttemptUpgradePartScan: Bool {
        hasMemoryAccess
    }

    private var hasMemoryAccess: Bool {
        checks.contains { $0.title == "메모리 접근" && $0.status == .passed }
    }

    public static func setup(paths: TrainerPaths, fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> TrainerReadinessReport {
        let wineOK = fileExists(paths.wine)
        let bottleOK = !paths.bottleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let toolsOK = fileExists(paths.trainer)
            && fileExists(paths.lunaPatch)
            && fileExists(paths.resourceProbe)
            && fileExists(paths.upgradePartProbe)
            && fileExists(paths.processProbe)
        let checks = [
            TrainerReadinessCheck(title: "CrossOver wine", status: wineOK ? .passed : .failed, detail: paths.wine.path),
            TrainerReadinessCheck(title: "Bottle", status: bottleOK ? .passed : .failed, detail: paths.bottleName),
            TrainerReadinessCheck(title: "Trainer tools", status: toolsOK ? .passed : .failed, detail: paths.trainerToolRoot.path),
            TrainerReadinessCheck(title: "게임 실행", status: .pending, detail: "게임에 연결하면 PRAGMATA.exe 실행 여부를 확인합니다"),
            TrainerReadinessCheck(title: "메모리 접근", status: .pending, detail: "게임에 연결하면 메모리 접근 권한을 확인합니다"),
            TrainerReadinessCheck(title: "Ammo 적용 위치", status: .pending, detail: "Ammo 적용 시 위치를 찾습니다"),
            TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .pending, detail: "Luna Filament 적용 시 위치를 찾습니다")
        ]
        return TrainerReadinessReport(state: (wineOK && bottleOK && toolsOK) ? .notChecked : .needsSetup, checks: checks)
    }

    public static func classifyConnectionProbeOutput(setupReport: TrainerReadinessReport, output: String) -> TrainerReadinessReport {
        guard setupReport.state != .needsSetup else { return setupReport }

        let pidMissing = output.contains("pid=0") || output.localizedCaseInsensitiveContains("PRAGMATA.exe was not found")
        let openOK = output.contains("open_process=ok")

        var checks = setupReport.checks.filter {
            $0.title != "게임 실행"
                && $0.title != "메모리 접근"
                && $0.title != "Ammo 적용 위치"
                && $0.title != "Luna Filament 적용 위치"
        }

        if pidMissing {
            checks.append(TrainerReadinessCheck(title: "게임 실행", status: .failed, detail: "PRAGMATA.exe를 찾지 못했습니다"))
            checks.append(TrainerReadinessCheck(title: "메모리 접근", status: .pending, detail: "PRAGMATA를 실행한 뒤 게임에 다시 연결하세요"))
            checks.append(TrainerReadinessCheck(title: "Ammo 적용 위치", status: .pending, detail: "게임 로드 후 적용할 수 있습니다"))
            checks.append(TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .pending, detail: "게임 로드 후 적용할 수 있습니다"))
            return TrainerReadinessReport(state: .gameNotRunning, checks: checks)
        }

        checks.append(TrainerReadinessCheck(title: "게임 실행", status: .passed, detail: "PRAGMATA.exe 실행 감지됨"))

        guard openOK else {
            checks.append(TrainerReadinessCheck(title: "메모리 접근", status: .failed, detail: "OpenProcess 실패"))
            checks.append(TrainerReadinessCheck(title: "Ammo 적용 위치", status: .pending, detail: "메모리 접근 확인 후 적용할 수 있습니다"))
            checks.append(TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .pending, detail: "메모리 접근 확인 후 적용할 수 있습니다"))
            return TrainerReadinessReport(state: .failed("메모리 접근 실패"), checks: checks)
        }

        checks.append(TrainerReadinessCheck(title: "메모리 접근", status: .passed, detail: "메모리 접근 확인됨 (open_process=ok)"))
        checks.append(TrainerReadinessCheck(title: "Ammo 적용 위치", status: .pending, detail: "Ammo 적용 시 위치를 찾습니다"))
        checks.append(TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .pending, detail: "Luna Filament 적용 시 위치를 찾습니다"))
        return TrainerReadinessReport(state: .gameDetected, checks: checks)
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

        var checks = setupReport.checks.filter {
            $0.title != "게임 실행"
                && $0.title != "메모리 접근"
                && $0.title != "Ammo 적용 위치"
                && $0.title != "Luna Filament 적용 위치"
        }

        if pidMissing {
            checks.append(TrainerReadinessCheck(title: "게임 실행", status: .failed, detail: "PRAGMATA.exe를 찾지 못했습니다"))
            checks.append(TrainerReadinessCheck(title: "메모리 접근", status: .pending, detail: "PRAGMATA를 실행한 뒤 게임에 다시 연결하세요"))
            checks.append(TrainerReadinessCheck(title: "Ammo 적용 위치", status: .pending, detail: "게임 로드 후 다시 연결하세요"))
            checks.append(TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .pending, detail: "게임 로드 후 다시 연결하세요"))
            return TrainerReadinessReport(state: .gameNotRunning, checks: checks)
        }

        checks.append(TrainerReadinessCheck(title: "게임 실행", status: .passed, detail: "PRAGMATA.exe 실행 감지됨"))

        guard openOK else {
            checks.append(TrainerReadinessCheck(title: "메모리 접근", status: .failed, detail: "OpenProcess 실패"))
            checks.append(TrainerReadinessCheck(title: "Ammo 적용 위치", status: .pending, detail: "메모리 접근 후 적용 위치를 찾을 수 있습니다"))
            checks.append(TrainerReadinessCheck(title: "Luna Filament 적용 위치", status: .pending, detail: "메모리 접근 후 적용 위치를 찾을 수 있습니다"))
            return TrainerReadinessReport(state: .failed("메모리 접근 실패"), checks: checks)
        }

        checks.append(TrainerReadinessCheck(title: "메모리 접근", status: .passed, detail: "메모리 접근 확인됨 (open_process=ok)"))

        checks.append(TrainerReadinessCheck(
            title: "Ammo 적용 위치",
            status: ammoReady ? .passed : .failed,
            detail: ammoReady ? "Ammo 적용 위치 확인됨" : "Ammo 적용 위치를 찾지 못했습니다"
        ))
        checks.append(TrainerReadinessCheck(
            title: "Luna Filament 적용 위치",
            status: lunaReady ? .passed : .failed,
            detail: lunaReady ? "Luna Filament 적용 위치 확인됨" : "Luna Filament 적용 위치를 찾지 못했습니다"
        ))

        return TrainerReadinessReport(state: (ammoReady && lunaReady) ? .applyReady : .gameDetected, checks: checks)
    }

    private static func integerValue(named name: String, in output: String) -> Int {
        guard let range = output.range(of: "\(name)=") else { return 0 }
        let tail = output[range.upperBound...]
        let digits = tail.prefix { $0.isNumber }
        return Int(digits) ?? 0
    }
}

public let defaultLunaFilamentTarget = 9999
public let defaultUpgradePartTarget = 33
private let requiredAmmoCacheAddressCount = 11

public struct TrainerUserConfig: Codable, Equatable, Sendable {
    public var winePath: String?
    public var bottleName: String?
    public var lunaFilamentTarget: Int?
    public var upgradePartTarget: Int?

    public init(
        winePath: String? = nil,
        bottleName: String? = nil,
        lunaFilamentTarget: Int? = nil,
        upgradePartTarget: Int? = nil
    ) {
        self.winePath = winePath?.nilIfEmpty
        self.bottleName = bottleName?.nilIfEmpty
        self.lunaFilamentTarget = lunaFilamentTarget.flatMap { $0 >= 0 ? $0 : nil }
        self.upgradePartTarget = upgradePartTarget.flatMap { $0 >= 0 ? $0 : nil }
    }
}

public struct TrainerMemoryAddressCache: Codable, Equatable, Sendable {
    public static let empty = TrainerMemoryAddressCache()

    public var ammoAddresses: [UInt64]
    public var lunaFilamentValueAddress: UInt64?
    public var upgradePartValueAddress: UInt64?
    public var upgradePartCurrentValue: Int?

    public init(
        ammoAddresses: [UInt64] = [],
        lunaFilamentValueAddress: UInt64? = nil,
        upgradePartValueAddress: UInt64? = nil,
        upgradePartCurrentValue: Int? = nil
    ) {
        self.ammoAddresses = Self.uniqueNonzero(ammoAddresses)
        self.lunaFilamentValueAddress = lunaFilamentValueAddress.flatMap { $0 == 0 ? nil : $0 }
        self.upgradePartValueAddress = upgradePartValueAddress.flatMap { $0 == 0 ? nil : $0 }
        self.upgradePartCurrentValue = upgradePartCurrentValue.flatMap { $0 >= 0 ? $0 : nil }
    }

    public var hasCompleteAmmoCache: Bool {
        ammoAddresses.count >= requiredAmmoCacheAddressCount
    }

    public var summaryTitle: String {
        if upgradePartValueAddress != nil {
            var labels: [String] = []
            if hasCompleteAmmoCache {
                labels.append("Ammo")
            } else if !ammoAddresses.isEmpty {
                labels.append("Ammo 부분")
            }
            if lunaFilamentValueAddress != nil {
                labels.append("Luna")
            }
            if let upgradePartCurrentValue {
                labels.append("Upgrade \(upgradePartCurrentValue)")
            } else {
                labels.append("Upgrade")
            }
            return "\(labels.joined(separator: "/")) cached · 재검증 후 사용"
        }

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

    public func merging(output: String) -> TrainerMemoryAddressCache {
        var next = self
        var scannedAmmoAddresses: [UInt64] = []
        var validCachedAmmoAddresses: [UInt64] = []
        for line in output.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("ammo_pattern=") {
                for key in ["first_orig", "first_boosted", "first_infinite", "addr"] {
                    if let value = Self.hexValue(named: key, in: line), value != 0 {
                        scannedAmmoAddresses.append(value)
                    }
                }
            } else if line.hasPrefix("ammo_cached_target") && !line.contains("valid=no") {
                for key in ["first_orig", "first_boosted", "first_infinite", "addr"] {
                    if let value = Self.hexValue(named: key, in: line), value != 0 {
                        validCachedAmmoAddresses.append(value)
                    }
                }
            }

            if line.hasPrefix("luna_candidate") || line.hasPrefix("luna_cached_candidate") {
                let currentValue = Self.intValue(named: "current_value", in: line)
                if currentValue != 0, let valueAddress = Self.hexValue(named: "value_addr", in: line), valueAddress != 0 {
                    next.lunaFilamentValueAddress = valueAddress
                }
            } else if line.hasPrefix("upgrade_part_candidate") {
                if let valueAddress = Self.hexValue(named: "value_addr", in: line), valueAddress != 0 {
                    next.upgradePartValueAddress = valueAddress
                    next.upgradePartCurrentValue = Self.intValue(named: "current_value", in: line)
                }
            }
        }
        if !scannedAmmoAddresses.isEmpty {
            next.ammoAddresses = Self.uniqueNonzero(scannedAmmoAddresses)
        } else if !validCachedAmmoAddresses.isEmpty {
            next.ammoAddresses = Self.uniqueNonzero(validCachedAmmoAddresses)
        } else {
            next.ammoAddresses = Self.uniqueNonzero(next.ammoAddresses)
        }
        return next
    }

    fileprivate var ammoCacheArgument: String? {
        guard hasCompleteAmmoCache else { return nil }
        return ammoAddresses.prefix(requiredAmmoCacheAddressCount).map(Self.hexString).joined(separator: ",")
    }

    fileprivate var lunaFilamentCacheArgument: String? {
        lunaFilamentValueAddress.map(Self.hexString)
    }

    private static func uniqueNonzero(_ values: [UInt64]) -> [UInt64] {
        var seen = Set<UInt64>()
        var result: [UInt64] = []
        for value in values where value != 0 {
            if seen.insert(value).inserted {
                result.append(value)
            }
        }
        return result
    }

    private static func hexString(_ value: UInt64) -> String {
        "0x" + String(value, radix: 16)
    }

    private static func hexValue(named name: String, in line: String) -> UInt64? {
        guard let raw = tokenValue(named: name, in: line) else { return nil }
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: ",;"))
        if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
            return UInt64(trimmed.dropFirst(2), radix: 16)
        }
        return UInt64(trimmed, radix: 16)
    }

    private static func intValue(named name: String, in line: String) -> Int? {
        guard let raw = tokenValue(named: name, in: line) else { return nil }
        return Int(raw.trimmingCharacters(in: CharacterSet(charactersIn: ",;")))
    }

    private static func tokenValue(named name: String, in line: String) -> String? {
        let prefix = "\(name)="
        return line.split(separator: " ").first { $0.hasPrefix(prefix) }.map {
            String($0.dropFirst(prefix.count))
        }
    }
}

public enum TrainerMemoryAddressCacheStore {
    public static func load(from url: URL) -> TrainerMemoryAddressCache {
        guard let data = try? Data(contentsOf: url) else { return .empty }
        return (try? JSONDecoder().decode(TrainerMemoryAddressCache.self, from: data)) ?? .empty
    }

    public static func save(_ cache: TrainerMemoryAddressCache, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder.sortedPrettyPrinted.encode(cache)
        try data.write(to: url, options: .atomic)
    }
}

public struct TrainerConfigurationSummaryItem: Equatable, Sendable {
    public let title: String
    public let detail: String

    public init(title: String, detail: String) {
        self.title = title
        self.detail = detail
    }
}

public enum TrainerSettingsMatrixAction: Equatable, Sendable {
    case chooseWine
    case editBottle
    case editLunaTarget
    case editUpgradeTarget
    case resetAddressCache
    case openLastLog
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
            TrainerSettingsMatrixRow(title: "Upgrade Target", detail: String(paths.upgradePartTarget), actionTitle: "수정", action: .editUpgradeTarget),
            TrainerSettingsMatrixRow(title: "Address Cache", detail: cache.summaryTitle, actionTitle: "초기화", action: .resetAddressCache),
            TrainerSettingsMatrixRow(title: "Log", detail: "마지막 실행 로그", actionTitle: "열기", action: .openLastLog)
        ]
    }
}

public struct TrainerCheatCardPresentation: Equatable, Sendable {
    public let title: String
    public let detail: String
    public let badgeTitle: String
    public let primaryActionTitle: String
    public let primaryAction: TrainerMenuAction
    public let primaryActionEnabled: Bool
    public let secondaryActionTitle: String?
    public let secondaryAction: TrainerMenuAction?

    public init(
        title: String,
        detail: String,
        badgeTitle: String,
        primaryActionTitle: String,
        primaryAction: TrainerMenuAction,
        primaryActionEnabled: Bool,
        secondaryActionTitle: String? = nil,
        secondaryAction: TrainerMenuAction? = nil
    ) {
        self.title = title
        self.detail = detail
        self.badgeTitle = badgeTitle
        self.primaryActionTitle = primaryActionTitle
        self.primaryAction = primaryAction
        self.primaryActionEnabled = primaryActionEnabled
        self.secondaryActionTitle = secondaryActionTitle
        self.secondaryAction = secondaryAction
    }
}

public struct TrainerCheatPanelPresentation: Equatable, Sendable {
    public let cards: [TrainerCheatCardPresentation]

    public init(paths: TrainerPaths, report: TrainerReadinessReport) {
        self.cards = [
            TrainerCheatCardPresentation(
                title: "Ammo",
                detail: "탄약 9999 적용. Cache 재검증 후 실패 시 target을 다시 찾습니다.",
                badgeTitle: report.canAttemptAmmoApply ? "Apply-ready" : "Connect first",
                primaryActionTitle: "Ammo 적용…",
                primaryAction: .applyAmmo,
                primaryActionEnabled: report.canAttemptAmmoApply,
                secondaryActionTitle: "원복",
                secondaryAction: .restoreAmmo
            ),
            TrainerCheatCardPresentation(
                title: "Luna Filament",
                detail: "설정된 목표값으로 적용합니다. 값 상한 없이 저장/수정할 수 있습니다.",
                badgeTitle: "Target \(paths.lunaFilamentTarget)",
                primaryActionTitle: "Luna 적용…",
                primaryAction: .applyLunaFilament,
                primaryActionEnabled: report.canAttemptLunaFilamentApply
            ),
            TrainerCheatCardPresentation(
                title: "강화 부품",
                detail: "Signature 후보가 정확히 1개일 때만 목표값을 적용합니다.",
                badgeTitle: "Target \(paths.upgradePartTarget)",
                primaryActionTitle: "강화 부품 적용…",
                primaryAction: .applyUpgradePart,
                primaryActionEnabled: report.canAttemptUpgradePartScan
            )
        ]
    }
}

public enum TrainerConsoleBadgeStyle: Equatable, Sendable {
    case offline
    case scanning
    case ready
    case warning
    case error
}

public struct TrainerConsolePresentation: Equatable, Sendable {
    public let title: String
    public let detail: String
    public let badgeTitle: String
    public let badgeStyle: TrainerConsoleBadgeStyle

    public init(report: TrainerReadinessReport, progressMessage: String? = nil) {
        if let progressMessage {
            self.title = progressMessage
            self.detail = "작업이 끝날 때까지 창을 열어 두세요."
            self.badgeTitle = "SCANNING"
            self.badgeStyle = .scanning
            return
        }

        switch report.state {
        case .needsSetup:
            self.title = "설정이 필요합니다."
            self.detail = "Wine 경로와 bottle 이름을 확인하세요."
            self.badgeTitle = "NEEDS SETUP"
            self.badgeStyle = .warning
        case .notChecked:
            self.title = "Setup first. Apply second."
            self.detail = "필요한 설정을 확인한 뒤 게임 연결을 확인하세요. 적용은 각 버튼에서 별도로 실행합니다."
            self.badgeTitle = "OFFLINE"
            self.badgeStyle = .offline
        case .gameNotRunning:
            self.title = "게임을 찾지 못했습니다."
            self.detail = "PRAGMATA를 실행한 뒤 다시 연결하세요."
            self.badgeTitle = "OFFLINE"
            self.badgeStyle = .warning
        case .gameDetected:
            self.title = "연결됨 — 개별 적용 가능"
            self.detail = "각 적용 버튼이 대상 위치를 찾고 바로 적용합니다."
            self.badgeTitle = "CONNECTED"
            self.badgeStyle = .ready
        case .applyReady:
            self.title = "연결됨 — 개별 기능 사용 가능"
            self.detail = "Ammo와 Luna Filament 적용 위치가 각각 확인됐습니다."
            self.badgeTitle = "READY"
            self.badgeStyle = .ready
        case .failed(let message):
            self.title = "게임 연결 실패"
            self.detail = message
            self.badgeTitle = "ERROR"
            self.badgeStyle = .error
        }
    }
}

public enum TrainerMenuAction: Equatable, Sendable {
    case openWindow
    case checkReadiness
    case applyAmmo
    case applyLunaFilament
    case applyUpgradePart
    case restoreAmmo
    case openSettings
    case openLastLog
    case quit
}

public struct TrainerMenuItemPresentation: Equatable, Sendable {
    public let title: String
    public let action: TrainerMenuAction
    public let isEnabled: Bool

    public init(title: String, action: TrainerMenuAction, isEnabled: Bool) {
        self.title = title
        self.action = action
        self.isEnabled = isEnabled
    }
}

public struct TrainerMenuPresentation: Equatable, Sendable {
    public let statusTitle: String
    public let items: [TrainerMenuItemPresentation]

    public init(report: TrainerReadinessReport, progressMessage: String?, isRunningAction: Bool) {
        let console = TrainerConsolePresentation(report: report, progressMessage: progressMessage)
        let actionsEnabled = !isRunningAction

        self.statusTitle = console.badgeTitle
        self.items = [
            TrainerMenuItemPresentation(title: "PRAGMATA Trainer 열기", action: .openWindow, isEnabled: true),
            TrainerMenuItemPresentation(title: "게임 연결 확인", action: .checkReadiness, isEnabled: actionsEnabled),
            TrainerMenuItemPresentation(title: "Ammo 적용…", action: .applyAmmo, isEnabled: report.canAttemptAmmoApply && actionsEnabled),
            TrainerMenuItemPresentation(title: "Luna 적용…", action: .applyLunaFilament, isEnabled: report.canAttemptLunaFilamentApply && actionsEnabled),
            TrainerMenuItemPresentation(title: "강화 부품 적용…", action: .applyUpgradePart, isEnabled: report.canAttemptUpgradePartScan && actionsEnabled),
            TrainerMenuItemPresentation(title: "탄약 원복…", action: .restoreAmmo, isEnabled: actionsEnabled),
            TrainerMenuItemPresentation(title: "설정…", action: .openSettings, isEnabled: actionsEnabled),
            TrainerMenuItemPresentation(title: "마지막 로그", action: .openLastLog, isEnabled: actionsEnabled),
            TrainerMenuItemPresentation(title: "종료", action: .quit, isEnabled: true)
        ]
    }
}

public struct TrainerStatusItemPresentation: Equatable, Sendable {
    public let title: String?
    public let iconResourceName: String
    public let accessibilityLabel: String
    public let toolTip: String

    public init(title: String?, iconResourceName: String, accessibilityLabel: String, toolTip: String) {
        self.title = title
        self.iconResourceName = iconResourceName
        self.accessibilityLabel = accessibilityLabel
        self.toolTip = toolTip
    }

    public static let `default` = TrainerStatusItemPresentation(
        title: nil,
        iconResourceName: "AppIcon",
        accessibilityLabel: "PRAGMATA Trainer",
        toolTip: "PRAGMATA Trainer"
    )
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
    public let upgradePartProbe: URL
    public let processProbe: URL
    public let lunaFilamentTarget: Int
    public let upgradePartTarget: Int
    public let menubarLastLog: URL
    public let configURL: URL
    public let targetCacheURL: URL

    public init(
        wine: URL,
        bottleName: String,
        trainerToolRoot: URL,
        trainer: URL,
        lunaPatch: URL,
        resourceProbe: URL,
        upgradePartProbe: URL,
        processProbe: URL,
        lunaFilamentTarget: Int,
        upgradePartTarget: Int,
        menubarLastLog: URL,
        configURL: URL,
        targetCacheURL: URL
    ) {
        self.wine = wine
        self.bottleName = bottleName
        self.trainerToolRoot = trainerToolRoot
        self.trainer = trainer
        self.lunaPatch = lunaPatch
        self.resourceProbe = resourceProbe
        self.upgradePartProbe = upgradePartProbe
        self.processProbe = processProbe
        self.lunaFilamentTarget = lunaFilamentTarget
        self.upgradePartTarget = upgradePartTarget
        self.menubarLastLog = menubarLastLog
        self.configURL = configURL
        self.targetCacheURL = targetCacheURL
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
        let upgradePartTarget = userConfig?.upgradePartTarget ?? defaultUpgradePartTarget
        let trainerToolRoot = findTrainerToolRoot(resourceRoot: resourceRoot, workingDirectory: workingDirectory)
        let wine = userConfig?.winePath.map { URL(fileURLWithPath: $0) }
            ?? environment["PRAGMATA_CROSSOVER_WINE"]?.nilIfEmpty.map { URL(fileURLWithPath: $0) }
            ?? findWine(homeDirectory: homeDirectory, environment: environment, crossoverAppCandidates: crossoverAppCandidates)
        let appSupport = appSupportDirectory(homeDirectory: homeDirectory)
        let log = appSupport.appendingPathComponent("_codex_pragmata_menubar_last.log")

        return TrainerPaths(
            wine: wine,
            bottleName: bottleName,
            trainerToolRoot: trainerToolRoot,
            trainer: trainerToolRoot.appendingPathComponent("pragmata_win_trainer.exe"),
            lunaPatch: trainerToolRoot.appendingPathComponent("pragmata_luna_patch.exe"),
            resourceProbe: trainerToolRoot.appendingPathComponent("pragmata_resource_probe.exe"),
            upgradePartProbe: trainerToolRoot.appendingPathComponent("pragmata_upgrade_part_probe.exe"),
            processProbe: trainerToolRoot.appendingPathComponent("pragmata_win_mem_probe.exe"),
            lunaFilamentTarget: lunaFilamentTarget,
            upgradePartTarget: upgradePartTarget,
            menubarLastLog: log,
            configURL: configURL,
            targetCacheURL: appSupport.appendingPathComponent("target-address-cache.json")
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
            PathDiagnostic(label: "Upgrade part probe", url: upgradePartProbe, exists: fileExists(upgradePartProbe)),
            PathDiagnostic(label: "Process probe", url: processProbe, exists: fileExists(processProbe)),
            PathDiagnostic(label: "Config file", url: configURL, exists: fileExists(configURL)),
            PathDiagnostic(label: "Target cache", url: targetCacheURL, exists: fileExists(targetCacheURL))
        ]
    }

    public var configurationSummaryItems: [TrainerConfigurationSummaryItem] {
        [
            TrainerConfigurationSummaryItem(title: "Bottle", detail: bottleName),
            TrainerConfigurationSummaryItem(title: "Luna 목표값", detail: String(lunaFilamentTarget)),
            TrainerConfigurationSummaryItem(title: "강화 부품 목표값", detail: String(upgradePartTarget)),
            TrainerConfigurationSummaryItem(title: "Tools", detail: containsRequiredTrainerTools(trainerToolRoot) ? "Ready" : "Missing")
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
    "pragmata_resource_probe.exe",
    "pragmata_upgrade_part_probe.exe",
    "pragmata_win_mem_probe.exe"
]

private func containsRequiredTrainerTools(_ root: URL) -> Bool {
    requiredTrainerToolNames.allSatisfy {
        FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
    }
}

public enum TrainerActionPlan {
    public static func readinessProbeCommands(paths: TrainerPaths) -> [TrainerCommand] {
        [
            TrainerAction.probeProcess.command(paths: paths)
        ]
    }

    public static func applyAmmoCommands(
        paths: TrainerPaths,
        readiness: TrainerReadinessReport,
        cache: TrainerMemoryAddressCache = .empty
    ) -> [TrainerCommand] {
        guard readiness.canAttemptAmmoApply else { return [] }
        return [TrainerAction.applyInfiniteAmmo.command(paths: paths, cache: cache)]
    }

    public static func applyLunaFilamentCommands(
        paths: TrainerPaths,
        readiness: TrainerReadinessReport,
        cache: TrainerMemoryAddressCache = .empty
    ) -> [TrainerCommand] {
        guard readiness.canAttemptLunaFilamentApply else { return [] }
        return [TrainerAction.patchLunaFilament.command(paths: paths, cache: cache)]
    }

    public static func restoreCommands(paths: TrainerPaths, cache: TrainerMemoryAddressCache = .empty) -> [TrainerCommand] {
        [
            TrainerAction.restoreAmmo.command(paths: paths, cache: cache)
        ]
    }

    public static func scanUpgradePartCommands(paths: TrainerPaths, readiness: TrainerReadinessReport) -> [TrainerCommand] {
        guard readiness.canAttemptUpgradePartScan else { return [] }
        return [TrainerAction.scanUpgradePart.command(paths: paths)]
    }

    public static func applyUpgradePartCommands(paths: TrainerPaths, readiness: TrainerReadinessReport) -> [TrainerCommand] {
        guard readiness.canAttemptUpgradePartScan else { return [] }
        return [TrainerAction.patchUpgradePart.command(paths: paths)]
    }
}

public enum TrainerAction: String, CaseIterable, Identifiable, Sendable {
    case probeProcess
    case applyInfiniteAmmo
    case restoreAmmo
    case scanAmmo
    case patchLunaFilament
    case scanLunaFilament
    case scanResourcePairsNonzero
    case scanUpgradePart
    case patchUpgradePart

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .probeProcess:
            return "게임 연결 확인"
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
        case .scanUpgradePart:
            return "강화 부품 조사"
        case .patchUpgradePart:
            return "강화 부품 적용"
        }
    }

    public var isWriteAction: Bool {
        switch self {
        case .applyInfiniteAmmo, .restoreAmmo, .patchLunaFilament, .patchUpgradePart:
            return true
        case .probeProcess, .scanAmmo, .scanLunaFilament, .scanResourcePairsNonzero, .scanUpgradePart:
            return false
        }
    }

    public func command(paths: TrainerPaths, cache: TrainerMemoryAddressCache = .empty) -> TrainerCommand {
        switch self {
        case .probeProcess:
            return wineCommand(executable: paths.processProbe, arguments: [], paths: paths)
        case .applyInfiniteAmmo:
            var arguments = ["--infinite-ammo"]
            if let cacheArgument = cache.ammoCacheArgument {
                arguments += ["--cached-ammo-addresses", cacheArgument]
            }
            return wineCommand(executable: paths.trainer, arguments: arguments, paths: paths)
        case .restoreAmmo:
            var arguments = ["--restore-ammo"]
            if let cacheArgument = cache.ammoCacheArgument {
                arguments += ["--cached-ammo-addresses", cacheArgument]
            }
            return wineCommand(executable: paths.trainer, arguments: arguments, paths: paths)
        case .scanAmmo:
            return wineCommand(executable: paths.trainer, arguments: ["--scan-ammo"], paths: paths)
        case .patchLunaFilament:
            var arguments = ["--patch-luna-filament", String(paths.lunaFilamentTarget)]
            if let cacheArgument = cache.lunaFilamentCacheArgument {
                arguments += ["--cached-luna-value-address", cacheArgument]
            }
            return wineCommand(executable: paths.lunaPatch, arguments: arguments, paths: paths)
        case .scanLunaFilament:
            return wineCommand(executable: paths.lunaPatch, arguments: ["--scan-luna-filament"], paths: paths)
        case .scanResourcePairsNonzero:
            return wineCommand(executable: paths.resourceProbe, arguments: ["--scan-resource-pairs-nonzero"], paths: paths)
        case .scanUpgradePart:
            return wineCommand(executable: paths.upgradePartProbe, arguments: ["--scan-upgrade-part"], paths: paths)
        case .patchUpgradePart:
            return wineCommand(executable: paths.upgradePartProbe, arguments: ["--patch-upgrade-part", String(paths.upgradePartTarget)], paths: paths)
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
