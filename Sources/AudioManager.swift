import CoreAudio
import Foundation

final class AudioManager {
    var onAudioStateChanged: (() -> Void)?
    private var isSwitching = false
    private var listenersRegistered = false
    private var watchedInputIDs: Set<AudioDeviceID> = []

    private static let selectorListeningMode: AudioObjectPropertySelector = 0x6C73746D // 'lstm'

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

        refreshInputRunningListeners()
    }

    func refreshInputRunningListeners() {
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let inputIDs = Set(allDevices().filter { $0.hasInput }.map { $0.id })

        for newID in inputIDs.subtracting(watchedInputIDs) {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListener(newID, &addr, audioPropertyListener, selfPtr)
        }
        watchedInputIDs = inputIDs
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

    func isAnyMicActive() -> Bool {
        for dev in allDevices() where dev.hasInput {
            var running: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(dev.id, &addr, 0, nil, &size, &running) == noErr, running != 0 {
                return true
            }
        }
        return false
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

    func isDefaultInputMuted() -> Bool {
        guard let id = defaultInputDeviceID() else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return false
    }

    @discardableResult
    func setDefaultInputMuted(_ muted: Bool) -> Bool {
        guard let id = defaultInputDeviceID() else { return false }
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectSetPropertyData(id, &addr, 0, nil, size, &value) == noErr {
            return true
        }
        return false
    }

    func getListeningMode(deviceID: AudioDeviceID) -> ListeningMode? {
        var addr = AudioObjectPropertyAddress(
            mSelector: Self.selectorListeningMode,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return ListeningMode(rawValue: value)
    }

    @discardableResult
    func setListeningMode(_ mode: ListeningMode, deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: Self.selectorListeningMode,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return false }
        var value = mode.rawValue
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &value) == noErr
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
            self?.refreshInputRunningListeners()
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
