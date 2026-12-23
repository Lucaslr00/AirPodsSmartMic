import AppKit
import Carbon
import Combine
import CoreAudio
import Foundation
import SwiftUI

// MARK: - Models

enum OperationMode: String, CaseIterable {
    case auto
    case desk
    case walk

    var title: String {
        switch self {
        case .auto: return "Automatico"
        case .desk: return "Mesa"
        case .walk: return "Andando"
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
}

// MARK: - CoreAudio Manager

final class AudioManager {
    var onAudioStateChanged: (() -> Void)?
    private var isSwitching = false
    private var listenersRegistered = false

    func startListening() {
        guard !listenersRegistered else { return }
        listenersRegistered = true

        let systemObj = AudioObjectID(kAudioObjectSystemObject)
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDevices
        ]

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        for selector in selectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListener(systemObj, &addr, audioPropertyListener, selfPtr)
        }
    }

    func allDevices() -> [AudioDeviceInfo] {
        var propSize: UInt32 = 0
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &propSize) == noErr,
              propSize > 0 else {
            return []
        }

        let count = Int(propSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &propSize, &ids) == noErr else {
            return []
        }

        return ids.compactMap { id in
            let name = deviceStringProperty(id: id, selector: kAudioDevicePropertyDeviceNameCFString) ?? "Unknown"
            let uid = deviceStringProperty(id: id, selector: kAudioDevicePropertyDeviceUID) ?? "\(id)"
            let transport = deviceUInt32Property(id: id, selector: kAudioDevicePropertyTransportType) ?? 0
            let hasIn = channelCount(id: id, scope: kAudioObjectPropertyScopeInput) > 0
            let hasOut = channelCount(id: id, scope: kAudioObjectPropertyScopeOutput) > 0
            return AudioDeviceInfo(id: id, name: name, uid: uid, transportType: transport, hasInput: hasIn, hasOutput: hasOut)
        }
    }

    func defaultOutputDeviceID() -> AudioDeviceID? {
        defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    func defaultInputDeviceID() -> AudioDeviceID? {
        defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice)
    }

    func setDefaultInputDevice(_ id: AudioDeviceID) {
        guard defaultInputDeviceID() != id else { return }
        isSwitching = true
        defer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.isSwitching = false
            }
        }

        var deviceID = id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &deviceID)
    }

    func findConnectedAirPodsOutput() -> AudioDeviceInfo? {
        guard let outID = defaultOutputDeviceID() else { return nil }
        let devices = allDevices()
        guard let currentOut = devices.first(where: { $0.id == outID }) else { return nil }
        if currentOut.isBluetooth && currentOut.hasOutput {
            return currentOut
        }
        return nil
    }

    func findAirPodsInput(matchingName name: String) -> AudioDeviceInfo? {
        let devices = allDevices()
        if let exact = devices.first(where: { $0.hasInput && $0.isBluetooth && $0.name == name }) {
            return exact
        }
        return devices.first(where: { $0.hasInput && $0.isBluetooth && $0.name.localizedCaseInsensitiveContains("AirPods") })
    }

    func deskMicCandidates() -> [AudioDeviceInfo] {
        allDevices().filter { $0.hasInput && !$0.isBluetooth }
    }

    func findPreferredDeskMic(preferredUID: String?) -> AudioDeviceInfo? {
        let candidates = deskMicCandidates()
        if let uid = preferredUID, let match = candidates.first(where: { $0.uid == uid }) {
            return match
        }
        if let builtIn = candidates.first(where: { $0.isBuiltIn }) {
            return builtIn
        }
        return candidates.first
    }

    fileprivate func handlePropertyChange() {
        if isSwitching { return }
        DispatchQueue.main.async { [weak self] in
            self?.onAudioStateChanged?()
        }
    }

    private func defaultDeviceID(selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var deviceID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return status == noErr ? deviceID : nil
    }

    private func deviceStringProperty(id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var unmanaged: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &unmanaged) { ptr in
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr)
        }
        guard status == noErr, let cfStr = unmanaged?.takeRetainedValue() else { return nil }
        return cfStr as String
    }

    private func deviceUInt32Property(id: AudioDeviceID, selector: AudioObjectPropertySelector) -> UInt32? {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private func channelCount(id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var size: UInt32 = 0
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else {
            return 0
        }
        let rawPtr = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPtr.deallocate() }

        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, rawPtr) == noErr else {
            return 0
        }
        let bufferList = rawPtr.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

private func audioPropertyListener(
    _ inObjectID: AudioObjectID,
    _ inNumberAddresses: UInt32,
    _ inAddresses: UnsafePointer<AudioObjectPropertyAddress>,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let clientData = inClientData else { return noErr }
    let manager = Unmanaged<AudioManager>.fromOpaque(clientData).takeUnretainedValue()
    manager.handlePropertyChange()
    return noErr
}

// MARK: - Bluetooth RSSI Monitor

final class BluetoothRSSIMonitor {
    private let queue = DispatchQueue(label: "com.lucas.airpodssmartmic.rssi", qos: .utility)
    private var timer: Timer?
    private var isPolling = false

    func start(onUpdate: @escaping (BluetoothDeviceMetrics?) -> Void) {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.poll(onUpdate: onUpdate)
        }
        timer?.tolerance = 0.3
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll(onUpdate: @escaping (BluetoothDeviceMetrics?) -> Void) {
        guard !isPolling else { return }
        isPolling = true
        queue.async { [weak self] in
            let result = Self.fetchMetrics(targetName: nil)
            DispatchQueue.main.async {
                self?.isPolling = false
                onUpdate(result)
            }
        }
    }

    private static func fetchMetrics(targetName: String?) -> BluetoothDeviceMetrics? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let btArray = json["SPBluetoothDataType"] as? [[String: Any]] else {
            return nil
        }

        for entry in btArray {
            guard let connected = entry["device_connected"] as? [[String: Any]] else { continue }
            for deviceDict in connected {
                for (name, rawInfo) in deviceDict {
                    guard let info = rawInfo as? [String: Any] else { continue }
                    let matchesTarget = targetName.map { name == $0 } ?? name.localizedCaseInsensitiveContains("AirPods")
                    if matchesTarget {
                        let rssiStr = info["device_rssi"] as? String
                        let rssiInt = rssiStr.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                            ?? (info["device_rssi"] as? Int)
                        return BluetoothDeviceMetrics(
                            name: name,
                            rssi: rssiInt,
                            leftBattery: info["device_batteryLevelLeft"] as? String,
                            rightBattery: info["device_batteryLevelRight"] as? String,
                            caseBattery: info["device_batteryLevelCase"] as? String
                        )
                    }
                }
            }
        }
        return nil
    }
}

// MARK: - Native Floating Capsule HUD

struct HUDCapsuleView: View {
    let title: String
    let subtitle: String
    let symbolName: String
    let accentColor: Color

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.2))
                    .frame(width: 38, height: 38)
                Image(systemName: symbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 320, height: 60)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
        )
    }
}

final class HUDWindow {
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?

    func show(title: String, subtitle: String, symbolName: String, accentColor: Color) {
        DispatchQueue.main.async { [weak self] in
            self?.present(title: title, subtitle: subtitle, symbolName: symbolName, accentColor: accentColor)
        }
    }

    private func present(title: String, subtitle: String, symbolName: String, accentColor: Color) {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)

        let width: CGFloat = 320
        let height: CGFloat = 60
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let originX = screenFrame.midX - width / 2
        let originY = screenFrame.minY + 92

        let panel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]

        let hosting = NSHostingView(rootView: HUDCapsuleView(
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            accentColor: accentColor
        ))
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        panel.contentView = hosting

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }

        self.panel = panel

        let workItem = DispatchWorkItem { [weak self] in
            guard let activePanel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                activePanel.animator().alphaValue = 0
            }, completionHandler: {
                activePanel.orderOut(nil)
            })
        }
        hideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: workItem)
    }
}

// MARK: - Smart Switch Controller

final class SmartSwitchController: ObservableObject {
    private let audioManager: AudioManager
    private let rssiMonitor: BluetoothRSSIMonitor
    private let hud = HUDWindow()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let mode = "operationMode"
        static let walkThreshold = "walkThreshold"
        static let preferredMicUID = "preferredDeskMicUID"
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

    @Published private(set) var activeState: ActiveState = .desk
    @Published private(set) var connectedAirPods: AudioDeviceInfo?
    @Published private(set) var latestMetrics: BluetoothDeviceMetrics?
    @Published private(set) var smoothedRSSI: Int?
    @Published private(set) var deskMicCandidatesList: [AudioDeviceInfo] = []
    @Published var launchAtLoginEnabled: Bool = LaunchAtLogin.isEnabled
    @Published var justCalibrated: Bool = false

    private var rssiWindow: [Int] = []
    private var consecutiveBeyondThreshold = 0

    init(audioManager: AudioManager, rssiMonitor: BluetoothRSSIMonitor) {
        self.audioManager = audioManager
        self.rssiMonitor = rssiMonitor

        let savedMode = defaults.string(forKey: Keys.mode).flatMap(OperationMode.init) ?? .auto
        self.operationMode = savedMode

        let savedThreshold = defaults.object(forKey: Keys.walkThreshold) as? Int ?? -70
        self.walkThreshold = savedThreshold

        self.preferredDeskMicUID = defaults.string(forKey: Keys.preferredMicUID)
    }

    func start() {
        audioManager.onAudioStateChanged = { [weak self] in
            self?.syncWithAudioState()
        }
        audioManager.startListening()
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
            switchTo(.desk, showHUD: true, reason: "Modo fixo na mesa")
        case .walk:
            switchTo(.walk, showHUD: true, reason: "Modo fixo andando")
        case .auto:
            switchTo(.desk, showHUD: true, reason: "Modo automatico ativo")
        }
        onIconNeedsUpdate?()
    }

    func setWalkThreshold(_ value: Int) {
        walkThreshold = max(-85, min(-55, value))
        consecutiveBeyondThreshold = 0
    }

    func calibrateAtDesk() {
        guard let rssi = latestMetrics?.rssi ?? smoothedRSSI else {
            hud.show(
                title: "Conecte os AirPods 4",
                subtitle: "Nao foi possivel ler o sinal agora",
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
            title: "Mesa calibrada (\(rssi) dBm)",
            subtitle: "Troca automatica em \(newThreshold) dBm",
            symbolName: "scope",
            accentColor: .cyan
        )
    }

    func toggleQuickMode() {
        if activeState == .desk {
            operationMode = .walk
            switchTo(.walk, showHUD: true, reason: "Atalho: microfone dos AirPods")
        } else {
            operationMode = .desk
            switchTo(.desk, showHUD: true, reason: "Atalho: audio limpo na mesa")
        }
        onIconNeedsUpdate?()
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

        connectedAirPods = audioManager.findConnectedAirPodsOutput()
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

    private func handleRSSIUpdate(_ metrics: BluetoothDeviceMetrics?) {
        guard connectedAirPods != nil else { return }
        latestMetrics = metrics

        guard let rssi = metrics?.rssi else { return }

        rssiWindow.append(rssi)
        if rssiWindow.count > 3 {
            rssiWindow.removeFirst()
        }
        let avg = rssiWindow.reduce(0, +) / rssiWindow.count
        smoothedRSSI = avg

        guard operationMode == .auto else { return }

        if activeState == .desk {
            if avg <= walkThreshold {
                consecutiveBeyondThreshold += 1
                if consecutiveBeyondThreshold >= 2 {
                    consecutiveBeyondThreshold = 0
                    switchTo(.walk, showHUD: true, reason: "Sinal \(avg) dBm: usando mic dos AirPods")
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
                    switchTo(.desk, showHUD: true, reason: "Sinal \(avg) dBm: audio limpo restaurado")
                    onIconNeedsUpdate?()
                }
            } else {
                consecutiveBeyondThreshold = 0
            }
        }
    }

    private func switchTo(_ newState: ActiveState, showHUD: Bool, reason: String) {
        activeState = newState
        guard let airPods = connectedAirPods else { return }

        if newState == .desk {
            applyDeskMic()
            if showHUD {
                hud.show(
                    title: "Modo Mesa: Audio Limpo",
                    subtitle: reason,
                    symbolName: "desktopcomputer",
                    accentColor: .cyan
                )
            }
        } else {
            applyAirPodsMic(name: airPods.name)
            if showHUD {
                hud.show(
                    title: "Modo Andando: Mic AirPods",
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

// MARK: - SwiftUI Popover UI

struct PopoverRootView: View {
    @ObservedObject var controller: SmartSwitchController
    let onQuit: () -> Void

    private var isConnected: Bool { controller.connectedAirPods != nil }
    private var isWalk: Bool { controller.activeState == .walk && isConnected }
    private var accentColor: Color {
        if !isConnected { return .gray }
        return isWalk ? .orange : .cyan
    }

    var body: some View {
        VStack(spacing: 12) {
            headerCard
            signalCard
            modeSelector
            settingsCard
            footerBar
        }
        .padding(14)
        .frame(width: 336)
        .background(VisualEffectBackground(material: .popover, blendingMode: .behindWindow))
    }

    private var headerCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.32), accentColor.opacity(0.12)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 46, height: 46)
                        .overlay(
                            Circle()
                                .strokeBorder(accentColor.opacity(0.45), lineWidth: 1)
                        )

                    Image(systemName: isWalk ? "figure.walk" : "airpods.gen4")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(accentColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(controller.connectedAirPods?.name ?? "AirPods desconectados")
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(accentColor)
                            .frame(width: 7, height: 7)
                        Text(statusSubtitle)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }

            if isConnected, let m = controller.latestMetrics,
               (m.leftBattery != nil || m.rightBattery != nil || m.caseBattery != nil) {
                HStack(spacing: 8) {
                    if let l = m.leftBattery {
                        BatteryPill(label: "E", valueText: l)
                    }
                    if let r = m.rightBattery {
                        BatteryPill(label: "D", valueText: r)
                    }
                    if let c = m.caseBattery {
                        BatteryPill(label: "Estojo", valueText: c)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    private var statusSubtitle: String {
        guard isConnected else { return "Conecte os AirPods na saida" }
        return isWalk ? "Mic AirPods ativo (HFP)" : "Audio Limpo (A2DP + Mic Mac)"
    }

    private var signalCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Sinal Bluetooth", systemImage: "dot.radiowaves.left.and.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if let rssi = controller.smoothedRSSI ?? controller.latestMetrics?.rssi {
                    Text("\(rssi) dBm")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accentColor)
                } else {
                    Text("Aguardando...")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }

            SignalMeterBar(
                rssi: controller.smoothedRSSI ?? controller.latestMetrics?.rssi,
                threshold: controller.walkThreshold,
                accentColor: accentColor
            )
            .frame(height: 12)

            HStack {
                Text("Troca em \(controller.walkThreshold) dBm")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    controller.calibrateAtDesk()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: controller.justCalibrated ? "checkmark.circle.fill" : "scope")
                        Text(controller.justCalibrated ? "Calibrado!" : "Calibrar Mesa")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        (controller.justCalibrated ? Color.green : accentColor).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(controller.justCalibrated ? .green : accentColor)
                }
                .buttonStyle(.plain)
                .disabled(!isConnected)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    private var modeSelector: some View {
        HStack(spacing: 8) {
            ForEach(OperationMode.allCases, id: \.self) { mode in
                let isSelected = controller.operationMode == mode
                let cardColor: Color = mode == .walk ? .orange : (mode == .desk ? .cyan : .blue)

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                        controller.setOperationMode(mode)
                    }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 15, weight: .semibold))
                        Text(mode.title)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        isSelected ? cardColor.opacity(0.22) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? cardColor.opacity(0.65) : Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .foregroundStyle(isSelected ? cardColor : .primary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var settingsCard: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Sensibilidade da Distancia")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Text("\(controller.walkThreshold) dBm")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Slider(
                    value: Binding(
                        get: { Double(controller.walkThreshold) },
                        set: { controller.setWalkThreshold(Int($0.rounded())) }
                    ),
                    in: -85...(-55),
                    step: 1
                )
                .controlSize(.small)

                HStack {
                    Text("Mais longe (-85)")
                    Spacer()
                    Text("Mais perto (-55)")
                }
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            }

            Divider().opacity(0.4)

            HStack {
                Text("Mic da Mesa")
                    .font(.system(size: 11.5, weight: .medium))
                Spacer()
                Picker("", selection: Binding(
                    get: { controller.preferredDeskMicUID ?? "" },
                    set: { controller.selectDeskMic(uid: $0) }
                )) {
                    ForEach(controller.deskMicCandidatesList) { mic in
                        Text(mic.name).tag(mic.uid)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 175)
            }

            Toggle("Iniciar com o macOS", isOn: Binding(
                get: { controller.launchAtLoginEnabled },
                set: { controller.setLaunchAtLogin($0) }
            ))
            .font(.system(size: 11.5, weight: .medium))
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    private var footerBar: some View {
        HStack {
            Button {
                controller.toggleQuickMode()
            } label: {
                HStack(spacing: 5) {
                    Text("Alternar rapido")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("⌥ ⇧ A")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button("Sair") {
                onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }
}

struct BatteryPill: View {
    let label: String
    let valueText: String

    private var percentage: Double {
        let digits = valueText.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        return min(100, max(0, Double(digits) ?? 0)) / 100.0
    }

    private var barColor: Color {
        if percentage <= 0.2 { return .red }
        if percentage <= 0.4 { return .yellow }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(4, geo.size.width * percentage))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct SignalMeterBar: View {
    let rssi: Int?
    let threshold: Int
    let accentColor: Color

    private func normalized(_ val: Int) -> Double {
        let clamped = min(-40, max(-90, val))
        return Double(clamped + 90) / 50.0
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let threshX = w * normalized(threshold)
            let fillW = rssi.map { w * normalized($0) } ?? 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                    .frame(height: 7)

                if rssi != nil {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.6), accentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, fillW), height: 7)
                        .animation(.easeOut(duration: 0.3), value: fillW)
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.75))
                    .frame(width: 2, height: 12)
                    .offset(x: threshX - 1)
            }
        }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - LaunchAgent Helper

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

// MARK: - AppDelegate & Popover

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let audioManager = AudioManager()
    private let rssiMonitor = BluetoothRSSIMonitor()
    private lazy var controller = SmartSwitchController(audioManager: audioManager, rssiMonitor: rssiMonitor)
    private var hotKeyRef: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.action = #selector(togglePopover)
            button.target = self
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: PopoverRootView(controller: controller) {
                NSApplication.shared.terminate(nil)
            }
        )

        controller.onIconNeedsUpdate = { [weak self] in
            self?.updateStatusIcon()
        }
        controller.start()
        registerGlobalHotKey()
        updateStatusIcon()
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func registerGlobalHotKey() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                delegate.controller.toggleQuickMode()
            }
            return noErr
        }, 1, &eventSpec, selfPtr, nil)

        let hotKeyID = EventHotKeyID(signature: OSType(0x4150534D), id: 1) // 'APSM'
        RegisterEventHotKey(
            UInt32(kVK_ANSI_A),
            UInt32(optionKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let symbolName: String
        if controller.connectedAirPods == nil {
            symbolName = "airpods"
        } else if controller.activeState == .walk {
            symbolName = "figure.walk"
        } else {
            symbolName = "airpods.gen4"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "AirPodsSmartMic")
            ?? NSImage(systemSymbolName: "airpods", accessibilityDescription: "AirPodsSmartMic")
        image?.isTemplate = true
        button.image = image
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
