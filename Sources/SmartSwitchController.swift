import Combine
import Foundation
import SwiftUI

enum LaunchAtLogin {
    private static let label = "com.lucas.airpodssmartmic"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents")
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        if enabled {
            let dir = plistURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let execPath = Bundle.main.executablePath ?? "/Applications/AirPodsSmartMic.app/Contents/MacOS/AirPodsSmartMic"
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: plistURL)
            }
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }
    }
}

final class SmartSwitchController: ObservableObject {
    private let audioManager: AudioManager
    private let rssiMonitor: BluetoothRSSIMonitor
    private let batteryStore = BatteryHistoryStore()
    private let motionManager = HeadMotionManager()
    private let soundEngine = SoundEngine()
    private let hud = HUDWindow()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let mode = "operationMode"
        static let walkThreshold = "walkThreshold"
        static let preferredMicUID = "preferredDeskMicUID"
        static let switchOnlyDuringCalls = "switchOnlyDuringCalls"
        static let callStartRule = "callStartListeningRule"
        static let callEndRule = "callEndListeningRule"
        static let soundsEnabled = "soundsEnabled"
        static let lowBatteryAlertEnabled = "lowBatteryAlertEnabled"
        static let lowBatteryThreshold = "lowBatteryThreshold"
        static let postureAlertEnabled = "postureAlertEnabled"
        static let postureDuration = "postureDuration"
        static let headGesturesEnabled = "headGesturesEnabled"
    }

    var onIconNeedsUpdate: (() -> Void)?

    @Published var operationMode: OperationMode {
        didSet { defaults.set(operationMode.rawValue, forKey: Keys.mode) }
    }

    @Published var walkThreshold: Int {
        didSet { defaults.set(walkThreshold, forKey: Keys.walkThreshold) }
    }

    var deskThreshold: Int { walkThreshold + 5 }

    @Published var preferredDeskMicUID: String? {
        didSet { defaults.set(preferredDeskMicUID, forKey: Keys.preferredMicUID) }
    }

    @Published var switchOnlyDuringCalls: Bool {
        didSet { defaults.set(switchOnlyDuringCalls, forKey: Keys.switchOnlyDuringCalls) }
    }

    @Published var callStartRule: CallListeningRule {
        didSet { defaults.set(callStartRule.rawValue, forKey: Keys.callStartRule) }
    }

    @Published var callEndRule: CallListeningRule {
        didSet { defaults.set(callEndRule.rawValue, forKey: Keys.callEndRule) }
    }

    @Published var soundsEnabled: Bool {
        didSet { defaults.set(soundsEnabled, forKey: Keys.soundsEnabled) }
    }

    @Published var lowBatteryAlertEnabled: Bool {
        didSet { defaults.set(lowBatteryAlertEnabled, forKey: Keys.lowBatteryAlertEnabled) }
    }

    @Published var lowBatteryThreshold: Int {
        didSet { defaults.set(lowBatteryThreshold, forKey: Keys.lowBatteryThreshold) }
    }

    @Published var postureAlertEnabled: Bool {
        didSet {
            defaults.set(postureAlertEnabled, forKey: Keys.postureAlertEnabled)
            motionManager.postureEnabled = postureAlertEnabled
            refreshMotionState()
        }
    }

    @Published var postureDurationSeconds: Int {
        didSet {
            defaults.set(postureDurationSeconds, forKey: Keys.postureDuration)
            motionManager.postureDurationSeconds = TimeInterval(postureDurationSeconds)
        }
    }

    @Published var headGesturesEnabled: Bool {
        didSet {
            defaults.set(headGesturesEnabled, forKey: Keys.headGesturesEnabled)
            motionManager.gesturesEnabled = headGesturesEnabled
            refreshMotionState()
        }
    }

    @Published private(set) var activeState: ActiveState = .desk
    @Published private(set) var connectedAirPods: AudioDeviceInfo?
    @Published private(set) var latestMetrics: BluetoothDeviceMetrics?
    @Published private(set) var smoothedRSSI: Int?
    @Published private(set) var deskMicCandidatesList: [AudioDeviceInfo] = []
    @Published private(set) var isCallActive: Bool = false
    @Published private(set) var currentListeningMode: ListeningMode?
    @Published private(set) var batterySamples: [BatterySample] = []
    @Published private(set) var currentPitchDegrees: Double = 0
    @Published var launchAtLoginEnabled: Bool = LaunchAtLogin.isEnabled
    @Published var justCalibrated: Bool = false
    @Published var selectedTab: PopoverTab = .dashboard

    var isMotionAvailable: Bool { motionManager.isAvailable }

    private var rssiWindow: [Int] = []
    private var consecutiveBeyondThreshold = 0
    private var wasCallActive = false

    init(audioManager: AudioManager, rssiMonitor: BluetoothRSSIMonitor) {
        self.audioManager = audioManager
        self.rssiMonitor = rssiMonitor

        self.operationMode = defaults.string(forKey: Keys.mode).flatMap(OperationMode.init) ?? .auto
        self.walkThreshold = defaults.object(forKey: Keys.walkThreshold) as? Int ?? -70
        self.preferredDeskMicUID = defaults.string(forKey: Keys.preferredMicUID)
        self.switchOnlyDuringCalls = defaults.object(forKey: Keys.switchOnlyDuringCalls) as? Bool ?? true
        self.callStartRule = defaults.string(forKey: Keys.callStartRule).flatMap(CallListeningRule.init) ?? .keep
        self.callEndRule = defaults.string(forKey: Keys.callEndRule).flatMap(CallListeningRule.init) ?? .keep
        self.soundsEnabled = defaults.object(forKey: Keys.soundsEnabled) as? Bool ?? true
        self.lowBatteryAlertEnabled = defaults.object(forKey: Keys.lowBatteryAlertEnabled) as? Bool ?? true
        self.lowBatteryThreshold = defaults.object(forKey: Keys.lowBatteryThreshold) as? Int ?? 20
        self.postureAlertEnabled = defaults.object(forKey: Keys.postureAlertEnabled) as? Bool ?? false
        self.postureDurationSeconds = defaults.object(forKey: Keys.postureDuration) as? Int ?? 30
        self.headGesturesEnabled = defaults.object(forKey: Keys.headGesturesEnabled) as? Bool ?? false
        self.batterySamples = batteryStore.samples

        motionManager.postureEnabled = postureAlertEnabled
        motionManager.postureDurationSeconds = TimeInterval(postureDurationSeconds)
        motionManager.gesturesEnabled = headGesturesEnabled
    }

    func start() {
        audioManager.onAudioStateChanged = { [weak self] in
            self?.syncWithAudioState()
        }
        audioManager.startListening()

        motionManager.onPitchUpdated = { [weak self] pitch in
            self?.currentPitchDegrees = pitch
        }
        motionManager.onPostureAlert = { [weak self] in
            self?.handlePostureAlert()
        }
        motionManager.onNodGesture = { [weak self] in
            guard let self, self.isCallActive else { return }
            self.toggleQuickMode()
        }
        motionManager.onShakeGesture = { [weak self] in
            guard let self, self.isCallActive else { return }
            self.toggleMicMute()
        }

        syncWithAudioState()

        rssiMonitor.start { [weak self] metrics in
            self?.handleRSSIUpdate(metrics)
        }
    }

    func setOperationMode(_ mode: OperationMode) {
        operationMode = mode
        consecutiveBeyondThreshold = 0
        switch mode {
        case .desk:
            switchTo(.desk, showHUD: true, reason: L10n.t("Modo fixo na mesa", "Locked to Desk mode"))
        case .walk:
            switchTo(.walk, showHUD: true, reason: L10n.t("Modo fixo andando", "Locked to Walking mode"))
        case .auto:
            switchTo(.desk, showHUD: true, reason: L10n.t("Modo automatico ativo", "Automatic mode active"))
        }
        onIconNeedsUpdate?()
    }

    func setWalkThreshold(_ value: Int) {
        walkThreshold = max(-85, min(-55, value))
        consecutiveBeyondThreshold = 0
    }

    func setListeningMode(_ mode: ListeningMode) {
        guard let airPods = connectedAirPods else { return }
        if audioManager.setListeningMode(mode, deviceID: airPods.id) {
            currentListeningMode = audioManager.getListeningMode(deviceID: airPods.id) ?? mode
        }
    }

    func calibrateAtDesk() {
        guard let rssi = latestMetrics?.rssi ?? smoothedRSSI else {
            hud.show(
                title: L10n.t("Conecte os AirPods 4", "Connect your AirPods"),
                subtitle: L10n.t("Nao foi possivel ler o sinal agora", "Could not read signal yet"),
                symbolName: "exclamationmark.triangle",
                accentColor: .orange
            )
            return
        }
        let newThreshold = max(-85, min(-55, rssi - 10))
        setWalkThreshold(newThreshold)
        justCalibrated = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.justCalibrated = false
        }
        hud.show(
            title: L10n.t("Mesa calibrada (\(rssi) dBm)", "Desk calibrated (\(rssi) dBm)"),
            subtitle: L10n.t("Troca automatica em \(newThreshold) dBm", "Auto switch at \(newThreshold) dBm"),
            symbolName: "scope",
            accentColor: .cyan
        )
    }

    func toggleQuickMode() {
        if activeState == .desk {
            operationMode = .walk
            switchTo(.walk, showHUD: true, reason: L10n.t("Atalho: microfone dos AirPods", "Shortcut: AirPods mic"))
        } else {
            operationMode = .desk
            switchTo(.desk, showHUD: true, reason: L10n.t("Atalho: audio limpo na mesa", "Shortcut: clean desk audio"))
        }
        onIconNeedsUpdate?()
    }

    func toggleMicMute() {
        let nowMuted = !audioManager.isDefaultInputMuted()
        if audioManager.setDefaultInputMuted(nowMuted) {
            if soundsEnabled {
                soundEngine.play(nowMuted ? .mute : .unmute)
            }
            hud.show(
                title: nowMuted ? L10n.t("Microfone Mutado", "Microphone Muted") : L10n.t("Microfone Ativo", "Microphone Unmuted"),
                subtitle: L10n.t("Gesto de cabeca detectado", "Head gesture detected"),
                symbolName: nowMuted ? "mic.slash.fill" : "mic.fill",
                accentColor: nowMuted ? .red : .green
            )
        }
    }

    func previewSound(_ style: ChimeStyle) {
        soundEngine.play(style)
    }

    func selectDeskMic(uid: String) {
        preferredDeskMicUID = uid
        if activeState == .desk && connectedAirPods != nil {
            applyDeskMic()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLogin.setEnabled(enabled)
        launchAtLoginEnabled = LaunchAtLogin.isEnabled
    }

    private func syncWithAudioState() {
        deskMicCandidatesList = audioManager.deskMicCandidates()
        if preferredDeskMicUID == nil {
            preferredDeskMicUID = audioManager.findPreferredDeskMic(preferredUID: nil)?.uid
        }

        let callNow = audioManager.isAnyMicActive()
        isCallActive = callNow
        connectedAirPods = audioManager.findConnectedAirPodsOutput()

        if let airPods = connectedAirPods {
            currentListeningMode = audioManager.getListeningMode(deviceID: airPods.id)
        } else {
            currentListeningMode = nil
        }

        if callNow != wasCallActive {
            wasCallActive = callNow
            handleCallTransition(inCall: callNow)
        }

        refreshMotionState()

        guard let airPods = connectedAirPods else {
            latestMetrics = nil
            smoothedRSSI = nil
            rssiWindow.removeAll()
            consecutiveBeyondThreshold = 0
            onIconNeedsUpdate?()
            return
        }

        if operationMode == .desk || (operationMode == .auto && activeState == .desk) {
            applyDeskMic()
        } else if operationMode == .walk || (operationMode == .auto && activeState == .walk) {
            applyAirPodsMic(name: airPods.name)
        }
        onIconNeedsUpdate?()
    }

    private func handleCallTransition(inCall: Bool) {
        guard let airPods = connectedAirPods else { return }

        if inCall {
            if let mode = callStartRule.targetMode {
                setListeningMode(mode)
            }
        } else {
            if let mode = callEndRule.targetMode {
                setListeningMode(mode)
            }
            if operationMode == .auto && switchOnlyDuringCalls && activeState == .walk {
                switchTo(.desk, showHUD: true, reason: L10n.t("Chamada encerrada: audio limpo", "Call ended: clean audio"))
                onIconNeedsUpdate?()
            }
        }
        _ = airPods
    }

    private func handleRSSIUpdate(_ metrics: BluetoothDeviceMetrics?) {
        guard connectedAirPods != nil else { return }
        latestMetrics = metrics

        if let metrics {
            if batteryStore.recordIfNeeded(left: metrics.leftPercent, right: metrics.rightPercent) {
                batterySamples = batteryStore.samples
            }
            if lowBatteryAlertEnabled,
               let lowLevel = batteryStore.shouldTriggerLowAlert(
                   left: metrics.leftPercent,
                   right: metrics.rightPercent,
                   threshold: lowBatteryThreshold
               ) {
                if soundsEnabled {
                    soundEngine.play(.lowBattery)
                }
                hud.show(
                    title: L10n.t("Bateria baixa (\(lowLevel)%)", "Low battery (\(lowLevel)%)"),
                    subtitle: L10n.t("Hora de colocar os AirPods no estojo", "Time to charge your AirPods"),
                    symbolName: "battery.25",
                    accentColor: .red
                )
            }
        }

        guard let rssi = metrics?.rssi else { return }

        rssiWindow.append(rssi)
        if rssiWindow.count > 3 {
            rssiWindow.removeFirst()
        }
        let avg = rssiWindow.reduce(0, +) / rssiWindow.count
        smoothedRSSI = avg

        guard operationMode == .auto else { return }

        if activeState == .desk {
            let canSwitchToWalk = !switchOnlyDuringCalls || isCallActive
            if canSwitchToWalk && avg <= walkThreshold {
                consecutiveBeyondThreshold += 1
                if consecutiveBeyondThreshold >= 2 {
                    consecutiveBeyondThreshold = 0
                    switchTo(.walk, showHUD: true, reason: L10n.t("Sinal \(avg) dBm: usando mic dos AirPods", "Signal \(avg) dBm: using AirPods mic"))
                    onIconNeedsUpdate?()
                }
            } else {
                consecutiveBeyondThreshold = 0
            }
        } else {
            if avg >= deskThreshold {
                consecutiveBeyondThreshold += 1
                if consecutiveBeyondThreshold >= 2 {
                    consecutiveBeyondThreshold = 0
                    switchTo(.desk, showHUD: true, reason: L10n.t("Sinal \(avg) dBm: audio limpo restaurado", "Signal \(avg) dBm: clean audio restored"))
                    onIconNeedsUpdate?()
                }
            } else {
                consecutiveBeyondThreshold = 0
            }
        }
    }

    private func handlePostureAlert() {
        if soundsEnabled {
            soundEngine.play(.postureAlert)
        }
        hud.show(
            title: L10n.t("Ajuste sua postura", "Check your posture"),
            subtitle: L10n.t("Cabeca inclinada para baixo por muito tempo", "Head tilted down for too long"),
            symbolName: "figure.stand",
            accentColor: .yellow
        )
    }

    private func refreshMotionState() {
        let shouldRun = connectedAirPods != nil && (postureAlertEnabled || headGesturesEnabled)
        motionManager.updateMonitoringState(shouldRun: shouldRun)
    }

    private func switchTo(_ newState: ActiveState, showHUD: Bool, reason: String) {
        let changed = activeState != newState
        activeState = newState
        guard let airPods = connectedAirPods else { return }

        if newState == .desk {
            applyDeskMic()
            if changed && soundsEnabled {
                soundEngine.play(.deskMode)
            }
            if showHUD {
                hud.show(
                    title: L10n.t("Modo Mesa: Audio Limpo", "Desk Mode: Clean Audio"),
                    subtitle: reason,
                    symbolName: "desktopcomputer",
                    accentColor: .cyan
                )
            }
        } else {
            applyAirPodsMic(name: airPods.name)
            if changed && soundsEnabled {
                soundEngine.play(.walkMode)
            }
            if showHUD {
                hud.show(
                    title: L10n.t("Modo Andando: Mic AirPods", "Walking Mode: AirPods Mic"),
                    subtitle: reason,
                    symbolName: "figure.walk",
                    accentColor: .orange
                )
            }
        }
    }

    private func applyDeskMic() {
        guard let mic = audioManager.findPreferredDeskMic(preferredUID: preferredDeskMicUID) else { return }
        audioManager.setDefaultInputDevice(mic.id)
    }

    private func applyAirPodsMic(name: String) {
        guard let mic = audioManager.findAirPodsInput(matchingName: name) else { return }
        audioManager.setDefaultInputDevice(mic.id)
    }
}
