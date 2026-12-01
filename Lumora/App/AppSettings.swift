import Foundation
import Combine

/// Persistent user preferences.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var smartAuto: Bool { didSet { d.set(smartAuto, forKey: "smartAuto") } }
    @Published var autoMacro: Bool { didSet { d.set(autoMacro, forKey: "autoMacro") } }
    @Published var maxResolution: Bool { didSet { d.set(maxResolution, forKey: "maxResolution") } }
    @Published var heif: Bool { didSet { d.set(heif, forKey: "heif") } }
    @Published var video4K: Bool { didSet { d.set(video4K, forKey: "video4K") } }
    @Published var video60: Bool { didSet { d.set(video60, forKey: "video60") } }
    @Published var stabilization: Bool { didSet { d.set(stabilization, forKey: "stabilization") } }
    @Published var showGrid: Bool { didSet { d.set(showGrid, forKey: "showGrid") } }
    @Published var showLevel: Bool { didSet { d.set(showLevel, forKey: "showLevel") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var mirrorFront: Bool { didSet { d.set(mirrorFront, forKey: "mirrorFront") } }
    @Published var volumeShutter: Bool { didSet { d.set(volumeShutter, forKey: "volumeShutter") } }
    @Published var proRAW: Bool { didSet { d.set(proRAW, forKey: "proRAW") } }

    private init() {
        d.register(defaults: [
            "smartAuto": true, "autoMacro": true, "maxResolution": true, "heif": true,
            "video4K": true, "video60": false, "stabilization": true,
            "showGrid": false, "showLevel": true, "haptics": true,
            "mirrorFront": true, "volumeShutter": true, "proRAW": false
        ])
        smartAuto = d.bool(forKey: "smartAuto")
        autoMacro = d.bool(forKey: "autoMacro")
        maxResolution = d.bool(forKey: "maxResolution")
        heif = d.bool(forKey: "heif")
        video4K = d.bool(forKey: "video4K")
        video60 = d.bool(forKey: "video60")
        stabilization = d.bool(forKey: "stabilization")
        showGrid = d.bool(forKey: "showGrid")
        showLevel = d.bool(forKey: "showLevel")
        haptics = d.bool(forKey: "haptics")
        mirrorFront = d.bool(forKey: "mirrorFront")
        volumeShutter = d.bool(forKey: "volumeShutter")
        proRAW = d.bool(forKey: "proRAW")
    }
}
