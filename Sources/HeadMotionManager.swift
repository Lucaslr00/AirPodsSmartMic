import CoreMotion
import Foundation

final class HeadMotionManager {
    private let manager = CMHeadphoneMotionManager()
    private let queue = OperationQueue()

    var onPitchUpdated: ((Double) -> Void)?
    var onPostureAlert: (() -> Void)?
    var onNodGesture: (() -> Void)?
    var onShakeGesture: (() -> Void)?

    var postureEnabled = false
    var gesturesEnabled = false
    var postureThresholdDegrees: Double = -22.0
    var postureDurationSeconds: TimeInterval = 30.0

    private var isRunning = false
    private var badPostureStart: Date?
    private var lastPostureAlert: Date = .distantPast
    private var lastGestureDate: Date = .distantPast

    var isAvailable: Bool {
        manager.isDeviceMotionAvailable
    }

    init() {
        queue.name = "com.lucas.airpodssmartmic.motion"
        queue.maxConcurrentOperationCount = 1
    }

    func updateMonitoringState(shouldRun: Bool) {
        if shouldRun && !isRunning && manager.isDeviceMotionAvailable {
            start()
        } else if !shouldRun && isRunning {
            stop()
        }
    }

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        badPostureStart = nil

        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.process(motion)
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        badPostureStart = nil
        manager.stopDeviceMotionUpdates()
    }

    private func process(_ motion: CMDeviceMotion) {
        let pitchDeg = motion.attitude.pitch * 180.0 / .pi
        DispatchQueue.main.async { [weak self] in
            self?.onPitchUpdated?(pitchDeg)
        }

        let now = Date()

        // Posture monitoring
        if postureEnabled {
            if pitchDeg <= postureThresholdDegrees {
                if badPostureStart == nil {
                    badPostureStart = now
                } else if let start = badPostureStart,
                          now.timeIntervalSince(start) >= postureDurationSeconds,
                          now.timeIntervalSince(lastPostureAlert) >= 45.0 {
                    lastPostureAlert = now
                    badPostureStart = now
                    DispatchQueue.main.async { [weak self] in
                        self?.onPostureAlert?()
                    }
                }
            } else {
                badPostureStart = nil
            }
        } else {
            badPostureStart = nil
        }

        // Head gestures (nod = pitch rate spike, shake = yaw rate spike)
        if gesturesEnabled && now.timeIntervalSince(lastGestureDate) >= 2.0 {
            let rx = abs(motion.rotationRate.x)
            let rz = abs(motion.rotationRate.z)
            let ry = abs(motion.rotationRate.y)

            if rx > 2.4 && rz < 1.3 && ry < 1.5 {
                lastGestureDate = now
                DispatchQueue.main.async { [weak self] in
                    self?.onNodGesture?()
                }
            } else if rz > 2.7 && rx < 1.3 {
                lastGestureDate = now
                DispatchQueue.main.async { [weak self] in
                    self?.onShakeGesture?()
                }
            }
        }
    }
}
