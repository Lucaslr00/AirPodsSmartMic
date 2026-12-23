import Foundation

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
