import AVFoundation
import SwiftUI

enum CaptureMode: String, CaseIterable, Identifiable {
    case pro = "PRO"
    case photo = "FOTO"
    case video = "VIDEO"
    var id: String { rawValue }
}

enum FlashSetting: String, CaseIterable {
    case auto, on, off
    var icon: String {
        switch self {
        case .auto: return "bolt.badge.automatic.fill"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        }
    }
    var next: FlashSetting {
        switch self {
        case .auto: return .on
        case .on: return .off
        case .off: return .auto
        }
    }
    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .auto: return .auto
        case .on: return .on
        case .off: return .off
        }
    }
}

enum TimerSetting: Int, CaseIterable {
    case off = 0, three = 3, ten = 10
    var next: TimerSetting {
        switch self {
        case .off: return .three
        case .three: return .ten
        case .ten: return .off
        }
    }
}

enum ProControl: String, CaseIterable, Identifiable {
    case ev = "EV", iso = "ISO", shutter = "S", wb = "WB", focus = "MF"
    var id: String { rawValue }
}

/// Manual values. `nil` means automatic.
struct ProValues: Equatable {
    var ev: Float = 0
    var iso: Float?
    var shutter: Double?   // seconds
    var kelvin: Float?
    var focus: Float?      // lens position 0...1

    var isAllAuto: Bool { ev == 0 && iso == nil && shutter == nil && kelvin == nil && focus == nil }
}

struct ProRanges: Equatable {
    var isoMin: Float = 50
    var isoMax: Float = 3200
    var shutterMin: Double = 1.0 / 8000.0
    var shutterMax: Double = 1.0 / 4.0
    var evMin: Float = -3
    var evMax: Float = 3
}

struct LiveReadout: Equatable {
    var iso: Float = 0
    var shutter: Double = 0
    var lensPosition: Float = 0
    var kelvin: Float = 5000
}

extension Comparable {
    func clamped(_ lo: Self, _ hi: Self) -> Self { min(max(self, lo), hi) }
}

enum Format {
    static func shutter(_ s: Double) -> String {
        if s <= 0 { return "—" }
        if s >= 0.5 { return String(format: "%.1f\"", s) }
        return "1/\(Int((1.0 / s).rounded()))"
    }
    static func ev(_ v: Float) -> String {
        let r = (v * 10).rounded() / 10
        if abs(r) < 0.05 { return "±0.0" }
        return String(format: "%+.1f", r)
    }
    static func zoom(_ z: CGFloat) -> String {
        if z < 1 { return String(format: ".%d", Int((z * 10).rounded())) }
        let r = (z * 10).rounded() / 10
        if r == r.rounded() { return "\(Int(r))" }
        return String(format: "%.1f", r)
    }
}
