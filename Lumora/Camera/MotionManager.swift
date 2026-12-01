import CoreMotion
import UIKit
import AVFoundation

/// Tracks physical device orientation (the UI is portrait-locked) and horizon tilt.
final class MotionManager: ObservableObject {
    @Published private(set) var orientation: UIDeviceOrientation = .portrait
    /// Rotation of the device around the screen normal, radians (0 = upright portrait).
    @Published private(set) var roll: Double = 0
    @Published private(set) var isLevel = false

    private let manager = CMMotionManager()

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            self.update(gx: g.x, gy: g.y, gz: g.z)
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }

    private func update(gx: Double, gy: Double, gz: Double) {
        // Ignore orientation changes when the phone lies flat.
        if abs(gz) < 0.8 {
            let newOrientation: UIDeviceOrientation
            if abs(gx) > abs(gy) + 0.15 {
                newOrientation = gx < 0 ? .landscapeLeft : .landscapeRight
            } else if abs(gy) > abs(gx) + 0.15 {
                newOrientation = gy < 0 ? .portrait : .portraitUpsideDown
            } else {
                newOrientation = orientation
            }
            if newOrientation != orientation { orientation = newOrientation }
        }
        let angle = atan2(gx, -gy)
        roll = angle
        let deviation = remainder(angle, .pi / 2)
        let level = abs(deviation) < (0.9 * .pi / 180) && abs(gz) < 0.8
        if level != isLevel {
            isLevel = level
            if level { Haptics.softTap() }
        }
    }

    /// Rotation to apply to icons so they stay upright.
    var iconRotation: Double {
        switch orientation {
        case .landscapeLeft: return 90
        case .landscapeRight: return -90
        case .portraitUpsideDown: return 180
        default: return 0
        }
    }

    var videoOrientation: AVCaptureVideoOrientation {
        switch orientation {
        case .landscapeLeft: return .landscapeRight
        case .landscapeRight: return .landscapeLeft
        case .portraitUpsideDown: return .portraitUpsideDown
        default: return .portrait
        }
    }
}
