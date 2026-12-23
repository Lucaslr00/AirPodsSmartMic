import Foundation

final class BatteryHistoryStore {
    private let fileURL: URL
    private(set) var samples: [BatterySample] = []
    private var lastSampleDate: Date = .distantPast
    private var lastLowAlertDate: Date = .distantPast

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AirPodsSmartMic", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("battery_history.json")
        load()
    }

    func recordIfNeeded(left: Int?, right: Int?) -> Bool {
        guard left != nil || right != nil else { return false }
        let now = Date()
        guard now.timeIntervalSince(lastSampleDate) >= 120 || samples.isEmpty else {
            return false
        }
        lastSampleDate = now
        samples.append(BatterySample(timestamp: now, left: left, right: right))

        let cutoff = now.addingTimeInterval(-24 * 3600)
        samples = samples.filter { $0.timestamp >= cutoff }
        if samples.count > 120 {
            samples.removeFirst(samples.count - 120)
        }
        save()
        return true
    }

    func shouldTriggerLowAlert(left: Int?, right: Int?, threshold: Int) -> Int? {
        let minLevel = [left, right].compactMap { $0 }.min()
        guard let level = minLevel, level <= threshold else { return nil }
        let now = Date()
        guard now.timeIntervalSince(lastLowAlertDate) >= 900 else { return nil }
        lastLowAlertDate = now
        return level
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([BatterySample].self, from: data) else {
            return
        }
        samples = decoded
        lastSampleDate = decoded.last?.timestamp ?? .distantPast
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(samples) else { return }
        try? data.write(to: fileURL)
    }
}
