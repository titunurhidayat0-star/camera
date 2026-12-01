import Photos
import UIKit
import ImageIO
import AVFoundation

enum PhotoLibrary {
    static func save(_ changes: @escaping () -> Void, completion: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { completion(false); return }
            PHPhotoLibrary.shared().performChanges(changes) { ok, _ in completion(ok) }
        }
    }

    static func savePhoto(_ data: Data, completion: @escaping (Bool) -> Void) {
        save({
            let req = PHAssetCreationRequest.forAsset()
            req.addResource(with: .photo, data: data, options: nil)
        }, completion: completion)
    }

    static func saveVideo(_ url: URL, completion: @escaping (Bool) -> Void) {
        save({
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = true
            let req = PHAssetCreationRequest.forAsset()
            req.addResource(with: .video, fileURL: url, options: options)
        }, completion: completion)
    }

    static func thumbnail(from data: Data, maxPixel: Int = 240) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func videoThumbnail(url: URL, completion: @escaping (UIImage?) -> Void) {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 240)
        gen.generateCGImageAsynchronously(for: .zero) { cg, _, _ in
            completion(cg.map { UIImage(cgImage: $0) })
        }
    }
}

/// One in-flight photo capture.
final class PhotoProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    private let willCapture: () -> Void
    private let completion: (UIImage?) -> Void
    private let finished: () -> Void
    private var data: Data?
    private var rawData: Data?

    init(willCapture: @escaping () -> Void,
         completion: @escaping (UIImage?) -> Void,
         finished: @escaping () -> Void) {
        self.willCapture = willCapture
        self.completion = completion
        self.finished = finished
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        DispatchQueue.main.async { self.willCapture() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil else { return }
        if photo.isRawPhoto { rawData = photo.fileDataRepresentation() } else { data = photo.fileDataRepresentation() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        guard let primary = rawData ?? data else {
            DispatchQueue.main.async { self.completion(nil) }
            finished()
            return
        }
        let thumb = PhotoLibrary.thumbnail(from: data ?? primary)
        DispatchQueue.main.async { self.completion(thumb) }
        // ProRAW is stored as the DNG original (Photos shows the RAW badge).
        PhotoLibrary.savePhoto(primary) { _ in }
        finished()
    }
}
