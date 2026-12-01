import SwiftUI
import AVFoundation
import AVKit

final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

/// Live camera preview with native UIKit gestures (lowest latency).
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var onTap: (CGPoint, CGPoint) -> Void
    var onLongPress: (CGPoint, CGPoint) -> Void
    var onPinch: (CGFloat, UIGestureRecognizer.State) -> Void
    var onVerticalPan: (CGFloat, UIGestureRecognizer.State) -> Void
    var onSwipe: (Int) -> Void           // -1 = left, +1 = right
    var onHardwareShutter: () -> Void
    var hardwareShutterEnabled: Bool = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.backgroundColor = .black
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        context.coordinator.view = v

        let c = context.coordinator
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap(_:)))
        let long = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.long(_:)))
        long.minimumPressDuration = 0.45
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        [tap, long, pinch, pan].forEach { v.addGestureRecognizer($0) }

        if #available(iOS 17.2, *) {
            let interaction = AVCaptureEventInteraction { event in
                if event.phase == .ended { c.parent.onHardwareShutter() }
            }
            interaction.isEnabled = hardwareShutterEnabled
            v.addInteraction(interaction)
            c.eventInteraction = interaction
        }
        return v
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        context.coordinator.parent = self
        if #available(iOS 17.2, *) {
            (context.coordinator.eventInteraction as? AVCaptureEventInteraction)?.isEnabled = hardwareShutterEnabled
        }
    }

    final class Coordinator: NSObject {
        var parent: CameraPreview
        weak var view: PreviewUIView?
        var eventInteraction: AnyObject?
        private var panAxis: Int = 0 // 0 undecided, 1 vertical, 2 horizontal

        init(_ parent: CameraPreview) { self.parent = parent }

        private func points(_ g: UIGestureRecognizer) -> (CGPoint, CGPoint)? {
            guard let v = view else { return nil }
            let p = g.location(in: v)
            return (p, v.previewLayer.captureDevicePointConverted(fromLayerPoint: p))
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            if let r = points(g) { parent.onTap(r.0, r.1) }
        }

        @objc func long(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let r = points(g) else { return }
            parent.onLongPress(r.0, r.1)
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            parent.onPinch(g.scale, g.state)
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let v = view else { return }
            let t = g.translation(in: v)
            switch g.state {
            case .began:
                panAxis = 0
            case .changed:
                if panAxis == 0, hypot(t.x, t.y) > 10 {
                    panAxis = abs(t.y) > abs(t.x) ? 1 : 2
                    if panAxis == 1 { parent.onVerticalPan(0, .began) }
                }
                if panAxis == 1 { parent.onVerticalPan(t.y, .changed) }
            case .ended, .cancelled, .failed:
                if panAxis == 1 {
                    parent.onVerticalPan(t.y, .ended)
                } else if panAxis == 2 {
                    let vx = g.velocity(in: v).x
                    if abs(t.x) > 60 || abs(vx) > 500 { parent.onSwipe(t.x < 0 ? -1 : 1) }
                }
                panAxis = 0
            default: break
            }
        }
    }
}
