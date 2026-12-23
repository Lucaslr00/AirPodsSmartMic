import CoreAudio
import Foundation

enum L10n {
    static var isPortuguese: Bool {
        Locale.preferredLanguages.first?.hasPrefix("pt") ?? true
    }

    static func t(_ pt: String, _ en: String) -> String {
        isPortuguese ? pt : en
    }
}

enum OperationMode: String, CaseIterable {
    case auto
    case desk
    case walk

    var title: String {
        switch self {
        case .auto: return L10n.t("Automatico", "Automatic")
        case .desk: return L10n.t("Mesa", "Desk")
        case .walk: return L10n.t("Andando", "Walking")
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "sparkles"
        case .desk: return "desktopcomputer"
        case .walk: return "figure.walk"
        }
    }
}

enum ActiveState: String {
    case desk
    case walk
}

enum ListeningMode: UInt32, CaseIterable, Identifiable {
    case off = 1
    case anc = 2
    case transparency = 3
    case adaptive = 4

    var id: UInt32 { rawValue }

    var title: String {
        switch self {
        case .off: return L10n.t("Desligado", "Off")
        case .anc: return L10n.t("ANC", "ANC")
        case .transparency: return L10n.t("Transp.", "Transp.")
        case .adaptive: return L10n.t("Adaptativo", "Adaptive")
        }
    }

    var symbol: String {
        switch self {
        case .off: return "speaker.slash"
        case .anc: return "ear.badge.waveform"
        case .transparency: return "ear"
        case .adaptive: return "waveform.circle"
        }
    }
}

enum CallListeningRule: String, CaseIterable, Identifiable {
    case keep
    case off
    case anc
    case transparency
    case adaptive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .keep: return L10n.t("Manter atual", "Keep current")
        case .off: return L10n.t("Desligado", "Off")
        case .anc: return L10n.t("Cancelamento (ANC)", "Noise Cancellation")
        case .transparency: return L10n.t("Transparencia", "Transparency")
        case .adaptive: return L10n.t("Adaptativo", "Adaptive")
        }
    }

    var targetMode: ListeningMode? {
        switch self {
        case .keep: return nil
        case .off: return .off
        case .anc: return .anc
        case .transparency: return .transparency
        case .adaptive: return .adaptive
        }
    }
}

struct AudioDeviceInfo: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
    let uid: String
    let transportType: UInt32
    let hasInput: Bool
    let hasOutput: Bool

    var isBluetooth: Bool {
        transportType == kAudioDeviceTransportTypeBluetooth ||
        transportType == kAudioDeviceTransportTypeBluetoothLE
    }

    var isBuiltIn: Bool {
        transportType == kAudioDeviceTransportTypeBuiltIn
    }
}

struct BluetoothDeviceMetrics {
    let name: String
    let rssi: Int?
    let leftBattery: String?
    let rightBattery: String?
    let caseBattery: String?

    var leftPercent: Int? { Self.parsePercent(leftBattery) }
    var rightPercent: Int? { Self.parsePercent(rightBattery) }
    var casePercent: Int? { Self.parsePercent(caseBattery) }

    private static func parsePercent(_ text: String?) -> Int? {
        guard let text else { return nil }
        let digits = text.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        return Int(digits)
    }
}

struct BatterySample: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let left: Int?
    let right: Int?

    init(timestamp: Date = Date(), left: Int?, right: Int?) {
        self.id = UUID()
        self.timestamp = timestamp
        self.left = left
        self.right = right
    }
}
