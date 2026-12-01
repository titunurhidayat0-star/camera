import UIKit

enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let select = UISelectionFeedbackGenerator()
    private static let notify = UINotificationFeedbackGenerator()

    private static var on: Bool { AppSettings.shared.haptics }

    static func prepare() { light.prepare(); rigid.prepare(); select.prepare() }
    static func tap() { guard on else { return }; light.impactOccurred() }
    static func shutter() { guard on else { return }; rigid.impactOccurred(intensity: 0.9) }
    static func softTap() { guard on else { return }; soft.impactOccurred() }
    static func tick() { guard on else { return }; select.selectionChanged() }
    static func success() { guard on else { return }; notify.notificationOccurred(.success) }
    static func warning() { guard on else { return }; notify.notificationOccurred(.warning) }
}
