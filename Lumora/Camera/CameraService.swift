import AVFoundation
import UIKit
import Combine
import SwiftUI

final class CameraService: NSObject, ObservableObject {
    enum Status { case idle, unauthorized, failed, running }

    // MARK: Published UI state (main thread only)
    @Published private(set) var status: Status = .idle
    @Published private(set) var mode: CaptureMode = .photo
    @Published private(set) var position: AVCaptureDevice.Position = .back
    @Published var flash: FlashSetting = .auto
    @Published private(set) var displayZoom: CGFloat = 1
    @Published private(set) var zoomPresets: [CGFloat] = [1]
    @Published private(set) var isRecording = false
    @Published private(set) var recordingSeconds = 0
    @Published private(set) var lastThumbnail: UIImage?
    @Published private(set) var thumbnailID = UUID()
    @Published private(set) var blink = false
    @Published private(set) var isSwitching = false
    @Published private(set) var lowLight = false
    @Published private(set) var macroActive = false
    @Published private(set) var supports48MP = false
    @Published private(set) var supportsProRAW = false
    @Published private(set) var hasFlash = true
    @Published private(set) var proRanges = ProRanges()
    @Published private(set) var readout = LiveReadout()
    @Published var proValues = ProValues()
    @Published private(set) var toast: String?
    @Published private(set) var exposureLocked = false

    let session = AVCaptureSession()

    // MARK: Session-queue state
    private let sessionQueue = DispatchQueue(label: "app.lumora.session", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var processors: [Int64: PhotoProcessor] = [:]
    private var isConfigured = false
    private var zoomBase: CGFloat = 1          // device factor for display "1×"
    private var maxDims = CMVideoDimensions(width: 0, height: 0)
    private var stdDims = CMVideoDimensions(width: 0, height: 0)
    private var observations: [NSKeyValueObservation] = []
    private var subjectObserver: NSObjectProtocol?
    private var qLowLight = false
    private var qMode: CaptureMode = .photo
    private var qPosition: AVCaptureDevice.Position = .back
    private var qProLens: CGFloat = 1
    private var userLockedFocus = false

    private var recordTimer: Timer?
    private var toastWork: DispatchWorkItem?
    private let settings = AppSettings.shared

    // MARK: Lifecycle

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            sessionQueue.async { self.configureAndRun() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    self.sessionQueue.async { self.configureAndRun() }
                } else {
                    DispatchQueue.main.async { self.status = .unauthorized }
                }
            }
        default:
            status = .unauthorized
        }
    }

    func stop() {
        sessionQueue.async {
            if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configureAndRun() {
        if !isConfigured {
            session.beginConfiguration()
            session.sessionPreset = .photo
            if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
            guard let device = makeDevice(), attach(device) else {
                session.commitConfiguration()
                DispatchQueue.main.async { self.status = .failed }
                return
            }
            configurePhotoOutput()
            session.commitConfiguration()
            isConfigured = true
            applyDeviceDefaults()
            NotificationCenter.default.addObserver(self, selector: #selector(sessionInterrupted),
                                                   name: .AVCaptureSessionWasInterrupted, object: session)
        }
        if !session.isRunning { session.startRunning() }
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.35)) { self.status = .running }
        }
    }

    @objc private func sessionInterrupted(_ note: Notification) {
        DispatchQueue.main.async {
            if self.isRecording { self.stopRecordingTimer() }
        }
    }

    // MARK: Devices

    private func makeDevice() -> AVCaptureDevice? {
        if qPosition == .front {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        if qMode == .pro {
            let type: AVCaptureDevice.DeviceType
            if qProLens < 1 { type = .builtInUltraWideCamera }
            else if qProLens > 1 { type = .builtInTelephotoCamera }
            else { type = .builtInWideAngleCamera }
            return AVCaptureDevice.default(type, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera,
                                                    .builtInDualCamera, .builtInWideAngleCamera]
        for t in types {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back) { return d }
        }
        return nil
    }

    /// Must be called inside begin/commitConfiguration.
    @discardableResult
    private func attach(_ device: AVCaptureDevice) -> Bool {
        let old = videoInput
        if let old { session.removeInput(old) }
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            if let old, session.canAddInput(old) { session.addInput(old) }
            return false
        }
        session.addInput(input)
        videoInput = input
        observe(device)
        computeZoomPresets(device)
        let flash = device.hasFlash || device.hasTorch
        DispatchQueue.main.async { self.hasFlash = flash }
        return true
    }

    private func configurePhotoOutput() {
        photoOutput.maxPhotoQualityPrioritization = .quality
        if #available(iOS 17.0, *) {
            if photoOutput.isZeroShutterLagSupported { photoOutput.isZeroShutterLagEnabled = true }
            if photoOutput.isResponsiveCaptureSupported { photoOutput.isResponsiveCaptureEnabled = true }
            if photoOutput.isFastCapturePrioritizationSupported { photoOutput.isFastCapturePrioritizationEnabled = true }
        }
        refreshPhotoDimensions()
    }

    private func refreshPhotoDimensions() {
        guard let device = videoInput?.device else { return }
        let dims = device.activeFormat.supportedMaxPhotoDimensions
        func px(_ d: CMVideoDimensions) -> Int { Int(d.width) * Int(d.height) }
        guard let best = dims.max(by: { px($0) < px($1) }) else { return }
        maxDims = best
        stdDims = dims.filter { px($0) <= 13_000_000 }.max(by: { px($0) < px($1) }) ?? best
        photoOutput.maxPhotoDimensions = best
        let has48 = px(best) > 40_000_000
        if photoOutput.isAppleProRAWSupported, !photoOutput.isAppleProRAWEnabled {
            photoOutput.isAppleProRAWEnabled = true
        }
        let raw = photoOutput.isAppleProRAWSupported && photoOutput.isAppleProRAWEnabled
        DispatchQueue.main.async { self.supports48MP = has48; self.supportsProRAW = raw }
    }

    private func applyDeviceDefaults() {
        guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
        if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
        if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5) }
        device.setExposureTargetBias(0, completionHandler: nil)
        device.isSubjectAreaChangeMonitoringEnabled = true
        if device.isSmoothAutoFocusSupported { device.isSmoothAutoFocusEnabled = (qMode == .video) }
        if device.isLowLightBoostSupported { device.automaticallyEnablesLowLightBoostWhenAvailable = true }
        if device.activeFormat.isVideoHDRSupported { device.automaticallyAdjustsVideoHDREnabled = true }
        if device.isVirtualDevice, device.primaryConstituentDeviceSwitchingBehavior != .unsupported {
            if settings.autoMacro {
                device.setPrimaryConstituentDeviceSwitchingBehavior(.auto, restrictedSwitchingBehaviorConditions: [])
            } else {
                device.setPrimaryConstituentDeviceSwitchingBehavior(.restricted, restrictedSwitchingBehaviorConditions: [.videoZoomChanged])
            }
        }
        device.videoZoomFactor = zoomBase.clamped(device.minAvailableVideoZoomFactor, device.maxAvailableVideoZoomFactor)
        userLockedFocus = false

        let ranges = ProRanges(
            isoMin: device.activeFormat.minISO,
            isoMax: device.activeFormat.maxISO,
            shutterMin: max(device.activeFormat.minExposureDuration.seconds, 1.0 / 16000.0),
            shutterMax: min(device.activeFormat.maxExposureDuration.seconds, 0.5),
            evMin: max(device.minExposureTargetBias, -3),
            evMax: min(device.maxExposureTargetBias, 3))
        let base = zoomBase
        DispatchQueue.main.async {
            self.proRanges = ranges
            self.displayZoom = self.qPosition == .back && self.qMode == .pro ? self.qProLens : 1
            if base > 0 { self.exposureLocked = false }
        }
    }

    private func computeZoomPresets(_ device: AVCaptureDevice) {
        var presets: [CGFloat] = []
        if device.position == .front {
            zoomBase = 1
            presets = [1]
        } else if qMode == .pro {
            zoomBase = 1 / qProLens
            if AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) != nil { presets.append(0.5) }
            presets.append(1)
            if AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: .back) != nil { presets.append(3) }
        } else {
            let switches = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
            let types = device.constituentDevices.map(\.deviceType)
            let hasUltra = types.contains(.builtInUltraWideCamera)
            let hasTele = types.contains(.builtInTelephotoCamera)
            zoomBase = (hasUltra ? switches.first : nil) ?? 1
            if hasUltra { presets.append((1 / zoomBase * 10).rounded() / 10) }
            presets.append(1)
            presets.append(2)
            if hasTele, let last = switches.last {
                presets.append((last / zoomBase).rounded())
            }
        }
        let p = presets
        DispatchQueue.main.async { self.zoomPresets = p }
    }

    private func observe(_ device: AVCaptureDevice) {
        observations.removeAll()
        if let o = subjectObserver { NotificationCenter.default.removeObserver(o) }

        let update: (AVCaptureDevice) -> Void = { [weak self] d in
            guard let self else { return }
            let iso = d.iso
            let dur = d.exposureDuration.seconds
            let low = iso > 1250 || dur > (1.0 / 25.0)
            let lens = d.lensPosition
            let tt = d.temperatureAndTintValues(for: d.deviceWhiteBalanceGains)
            DispatchQueue.main.async {
                self.readout = LiveReadout(iso: iso, shutter: dur, lensPosition: lens, kelvin: tt.temperature)
                if low != self.lowLight { withAnimation(Theme.spring) { self.lowLight = low } }
            }
            self.qLowLight = low
        }
        observations.append(device.observe(\.iso, options: [.new]) { d, _ in update(d) })
        observations.append(device.observe(\.lensPosition, options: [.new]) { d, _ in update(d) })

        if device.isVirtualDevice {
            observations.append(device.observe(\.activePrimaryConstituent, options: [.new]) { [weak self] d, _ in
                guard let self else { return }
                let isUltra = d.activePrimaryConstituent?.deviceType == .builtInUltraWideCamera
                let macro = isUltra && d.videoZoomFactor >= self.zoomBase * 0.98
                DispatchQueue.main.async {
                    if macro != self.macroActive {
                        withAnimation(Theme.spring) { self.macroActive = macro }
                        if macro { Haptics.softTap() }
                    }
                }
            })
        }

        subjectObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceSubjectAreaDidChange, object: device, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.sessionQueue.async {
                guard !self.userLockedFocus, self.proValues.focus == nil else { return }
                self.resetFocusToCenter()
            }
        }
    }

    private func resetFocusToCenter() {
        guard let d = videoInput?.device, (try? d.lockForConfiguration()) != nil else { return }
        defer { d.unlockForConfiguration() }
        let c = CGPoint(x: 0.5, y: 0.5)
        if d.isFocusPointOfInterestSupported, d.isFocusModeSupported(.continuousAutoFocus) {
            d.focusPointOfInterest = c; d.focusMode = .continuousAutoFocus
        }
        if d.isExposurePointOfInterestSupported, d.exposureMode != .custom,
           d.isExposureModeSupported(.continuousAutoExposure) {
            d.exposurePointOfInterest = c; d.exposureMode = .continuousAutoExposure
        }
    }

    // MARK: Mode / camera switching

    func setMode(_ newMode: CaptureMode) {
        guard newMode != mode, !isRecording, status == .running else { return }
        let old = mode
        withAnimation(Theme.snappy) { isSwitching = true }
        mode = newMode
        proValues = ProValues()
        currentProLens = 1
        let pos = position
        if newMode == .video { requestMicIfNeeded() }
        sessionQueue.async {
            self.qMode = newMode
            self.session.beginConfiguration()
            if newMode == .video {
                if self.session.canAddOutput(self.movieOutput) { self.session.addOutput(self.movieOutput) }
                self.addAudioIfAuthorized()
                self.session.sessionPreset = .high
            } else {
                if self.session.outputs.contains(self.movieOutput) { self.session.removeOutput(self.movieOutput) }
                if let a = self.audioInput { self.session.removeInput(a); self.audioInput = nil }
                self.session.sessionPreset = .photo
            }
            if pos == .back && ((newMode == .pro) != (old == .pro)) {
                self.qProLens = 1
                if let dev = self.makeDevice() { self.attach(dev) }
            } else if let dev = self.videoInput?.device {
                self.computeZoomPresets(dev)
            }
            self.session.commitConfiguration()
            if newMode == .video { self.configureVideoFormat() }
            self.refreshPhotoDimensions()
            self.applyDeviceDefaults()
            self.finishSwitch()
        }
    }

    func flipCamera() {
        guard !isRecording, status == .running else { return }
        let newPos: AVCaptureDevice.Position = position == .back ? .front : .back
        withAnimation(Theme.snappy) { isSwitching = true }
        position = newPos
        proValues = ProValues()
        currentProLens = 1
        macroActive = false
        sessionQueue.async {
            self.qPosition = newPos
            self.qProLens = 1
            self.session.beginConfiguration()
            if let dev = self.makeDevice() { self.attach(dev) }
            if self.qMode != .video { self.session.sessionPreset = .photo }
            self.session.commitConfiguration()
            if self.qMode == .video { self.configureVideoFormat() }
            self.refreshPhotoDimensions()
            self.applyDeviceDefaults()
            self.finishSwitch()
        }
    }

    private func finishSwitch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            withAnimation(.easeOut(duration: 0.3)) { self.isSwitching = false }
        }
    }

    /// Re-apply settings changed in the settings sheet.
    func applySettings() {
        sessionQueue.async {
            guard self.isConfigured else { return }
            if self.qMode == .video { self.configureVideoFormat() }
            self.applyDeviceDefaults()
        }
    }

    private func requestMicIfNeeded() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { return }
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            guard granted else { return }
            self.sessionQueue.async {
                guard self.qMode == .video, self.audioInput == nil else { return }
                self.session.beginConfiguration()
                self.addAudioIfAuthorized()
                self.session.commitConfiguration()
            }
        }
    }

    private func addAudioIfAuthorized() {
        guard audioInput == nil,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let mic = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: mic),
              session.canAddInput(input) else { return }
        session.addInput(input)
        audioInput = input
    }

    private func configureVideoFormat() {
        guard let device = videoInput?.device else { return }
        let w: Int32 = settings.video4K ? 3840 : 1920
        let h: Int32 = settings.video4K ? 2160 : 1080
        let fps: Double = settings.video60 ? 60 : 30
        let candidates = device.formats.filter { f in
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return d.width == w && d.height == h &&
                f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= fps }
        }
        let chosen = candidates.first(where: {
            CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                && $0.isVideoHDRSupported
        }) ?? candidates.first(where: {
            CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }) ?? candidates.first

        if let fmt = chosen, (try? device.lockForConfiguration()) != nil {
            device.activeFormat = fmt
            let dur = CMTime(value: 1, timescale: CMTimeScale(fps))
            device.activeVideoMinFrameDuration = dur
            device.activeVideoMaxFrameDuration = dur
            device.unlockForConfiguration()
        }

        if let conn = movieOutput.connection(with: .video) {
            if conn.isVideoStabilizationSupported {
                let fmt = device.activeFormat
                if !settings.stabilization {
                    conn.preferredVideoStabilizationMode = .off
                } else if fmt.isVideoStabilizationModeSupported(.cinematicExtended) {
                    conn.preferredVideoStabilizationMode = .cinematicExtended
                } else if fmt.isVideoStabilizationModeSupported(.cinematic) {
                    conn.preferredVideoStabilizationMode = .cinematic
                } else {
                    conn.preferredVideoStabilizationMode = .auto
                }
            }
            if movieOutput.availableVideoCodecTypes.contains(.hevc) {
                movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: conn)
            }
        }
        if let dev = videoInput?.device { computeZoomPresets(dev) }
    }

    // MARK: Zoom

    func setZoom(_ display: CGFloat, animated: Bool) {
        if mode == .pro && position == .back,
           zoomPresets.contains(display), display != proLensDisplay {
            switchProLens(display)
            return
        }
        let minDisplay: CGFloat = (mode == .pro) ? proLensDisplay : (zoomPresets.first ?? 1)
        let maxDisplay: CGFloat = position == .front ? 5 : 25
        let target = display.clamped(minDisplay, maxDisplay)
        displayZoom = target
        sessionQueue.async {
            guard let d = self.videoInput?.device, (try? d.lockForConfiguration()) != nil else { return }
            defer { d.unlockForConfiguration() }
            let factor = (target * self.zoomBase).clamped(d.minAvailableVideoZoomFactor, d.maxAvailableVideoZoomFactor)
            if animated {
                d.ramp(toVideoZoomFactor: factor, withRate: 14)
            } else {
                d.cancelVideoZoomRamp()
                d.videoZoomFactor = factor
            }
        }
    }

    private var proLensDisplay: CGFloat { position == .back && mode == .pro ? currentProLens : 1 }
    @Published private(set) var currentProLens: CGFloat = 1

    private func switchProLens(_ lens: CGFloat) {
        guard !isRecording else { return }
        withAnimation(Theme.snappy) { isSwitching = true }
        currentProLens = lens
        displayZoom = lens
        let values = proValues
        sessionQueue.async {
            self.qProLens = lens
            self.session.beginConfiguration()
            if let dev = self.makeDevice() { self.attach(dev) }
            self.session.commitConfiguration()
            self.refreshPhotoDimensions()
            self.applyDeviceDefaults()
            self.applyProNow(values)
            self.finishSwitch()
        }
    }

    // MARK: Focus & exposure

    func focus(at devicePoint: CGPoint, lock: Bool) {
        let manualFocus = proValues.focus != nil
        let manualExposure = proValues.iso != nil || proValues.shutter != nil
        exposureLocked = lock
        if mode != .pro { proValues.ev = 0 }
        sessionQueue.async {
            guard let d = self.videoInput?.device, (try? d.lockForConfiguration()) != nil else { return }
            defer { d.unlockForConfiguration() }
            self.userLockedFocus = lock
            if !manualFocus, d.isFocusPointOfInterestSupported, d.isFocusModeSupported(.autoFocus) {
                d.focusPointOfInterest = devicePoint
                d.focusMode = .autoFocus
            }
            if !manualExposure, d.isExposurePointOfInterestSupported, d.isExposureModeSupported(.autoExpose) {
                d.exposurePointOfInterest = devicePoint
                d.exposureMode = .autoExpose
            }
            if self.qMode != .pro { d.setExposureTargetBias(0, completionHandler: nil) }
            d.isSubjectAreaChangeMonitoringEnabled = !lock
        }
    }

    /// Quick exposure tweak from dragging the sun slider.
    func setExposureBias(_ ev: Float) {
        proValues.ev = ev.clamped(proRanges.evMin, proRanges.evMax)
        let v = proValues.ev
        sessionQueue.async {
            guard let d = self.videoInput?.device, (try? d.lockForConfiguration()) != nil else { return }
            d.setExposureTargetBias(v, completionHandler: nil)
            d.unlockForConfiguration()
        }
    }

    // MARK: PRO manual controls

    func applyPro() {
        let v = proValues
        sessionQueue.async { self.applyProNow(v) }
    }

    private func applyProNow(_ v: ProValues) {
        guard let d = videoInput?.device, (try? d.lockForConfiguration()) != nil else { return }
        defer { d.unlockForConfiguration() }

        if v.iso != nil || v.shutter != nil, d.isExposureModeSupported(.custom) {
            let iso = (v.iso ?? d.iso).clamped(d.activeFormat.minISO, d.activeFormat.maxISO)
            let minD = d.activeFormat.minExposureDuration.seconds
            let maxD = d.activeFormat.maxExposureDuration.seconds
            let secs = (v.shutter ?? d.exposureDuration.seconds).clamped(minD, maxD)
            d.setExposureModeCustom(duration: CMTime(seconds: secs, preferredTimescale: 1_000_000_000),
                                    iso: iso, completionHandler: nil)
        } else if d.exposureMode == .custom, d.isExposureModeSupported(.continuousAutoExposure) {
            d.exposureMode = .continuousAutoExposure
        }
        d.setExposureTargetBias(v.ev.clamped(d.minExposureTargetBias, d.maxExposureTargetBias), completionHandler: nil)

        if let k = v.kelvin, d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
            var g = d.deviceWhiteBalanceGains(for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: k, tint: 0))
            let maxG = d.maxWhiteBalanceGain
            g.redGain = g.redGain.clamped(1, maxG)
            g.greenGain = g.greenGain.clamped(1, maxG)
            g.blueGain = g.blueGain.clamped(1, maxG)
            d.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
        } else if v.kelvin == nil, d.whiteBalanceMode == .locked,
                  d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            d.whiteBalanceMode = .continuousAutoWhiteBalance
        }

        if let f = v.focus, d.isLockingFocusWithCustomLensPositionSupported {
            d.setFocusModeLocked(lensPosition: f.clamped(0, 1), completionHandler: nil)
        } else if v.focus == nil, d.focusMode == .locked, d.isFocusModeSupported(.continuousAutoFocus) {
            d.focusMode = .continuousAutoFocus
        }
    }

    func resetPro(_ control: ProControl) {
        switch control {
        case .ev: proValues.ev = 0
        case .iso: proValues.iso = nil
        case .shutter: proValues.shutter = nil
        case .wb: proValues.kelvin = nil
        case .focus: proValues.focus = nil
        }
        applyPro()
    }

    // MARK: Capture

    func capturePhoto(orientation: AVCaptureVideoOrientation) {
        guard status == .running, mode != .video else { return }
        Haptics.shutter()
        let flash = self.flash
        let smart = settings.smartAuto
        let want48 = settings.maxResolution
        let heif = settings.heif
        let mirror = settings.mirrorFront
        let wantRAW = settings.proRAW && mode == .pro && supportsProRAW
        sessionQueue.async {
            let out = self.photoOutput
            var s: AVCapturePhotoSettings
            let rawType = out.availableRawPhotoPixelFormatTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
            if wantRAW, out.isAppleProRAWEnabled, let rawType {
                let processed: [String: Any] = out.availablePhotoCodecTypes.contains(.hevc)
                    ? [AVVideoCodecKey: AVVideoCodecType.hevc] : [AVVideoCodecKey: AVVideoCodecType.jpeg]
                s = AVCapturePhotoSettings(rawPixelFormatType: rawType, processedFormat: processed)
            } else if heif, out.availablePhotoCodecTypes.contains(.hevc) {
                s = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                s = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            }
            let device = self.videoInput?.device
            if device?.hasFlash == true {
                let fm: AVCaptureDevice.FlashMode = smart && flash == .auto ? .auto : flash.avMode
                if out.supportedFlashModes.contains(fm) { s.flashMode = fm }
            }
            // Smart resolution: 48MP in good light, binned 12MP in low light for less noise.
            var dims = self.stdDims
            if want48 && self.maxDims.width > 0 {
                dims = (smart && self.qLowLight) ? self.stdDims : self.maxDims
            }
            if dims.width > 0 { s.maxPhotoDimensions = dims }
            s.photoQualityPrioritization = smart ? .quality : .balanced
            if let conn = out.connection(with: .video) {
                if conn.isVideoOrientationSupported { conn.videoOrientation = orientation }
                if conn.isVideoMirroringSupported {
                    conn.automaticallyAdjustsVideoMirroring = false
                    conn.isVideoMirrored = self.qPosition == .front && mirror
                }
            }
            let id = s.uniqueID
            let processor = PhotoProcessor(
                willCapture: { [weak self] in self?.flashBlink() },
                completion: { [weak self] img in
                    guard let self else { return }
                    if let img {
                        withAnimation(Theme.spring) {
                            self.lastThumbnail = img
                            self.thumbnailID = UUID()
                        }
                    } else {
                        self.showToast("Gagal menyimpan foto")
                    }
                },
                finished: { [weak self] in
                    self?.sessionQueue.async { self?.processors[id] = nil }
                })
            self.processors[id] = processor
            out.capturePhoto(with: s, delegate: processor)
        }
    }

    private func flashBlink() {
        blink = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.easeOut(duration: 0.22)) { self.blink = false }
        }
    }

    func toggleRecording(orientation: AVCaptureVideoOrientation) {
        guard mode == .video, status == .running else { return }
        Haptics.shutter()
        if isRecording {
            sessionQueue.async { if self.movieOutput.isRecording { self.movieOutput.stopRecording() } }
            return
        }
        let torch = flash == .on
        let mirror = settings.mirrorFront
        sessionQueue.async {
            guard !self.movieOutput.isRecording, let conn = self.movieOutput.connection(with: .video) else { return }
            if conn.isVideoOrientationSupported { conn.videoOrientation = orientation }
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = self.qPosition == .front && mirror
            }
            if torch, let d = self.videoInput?.device, d.hasTorch, (try? d.lockForConfiguration()) != nil {
                d.torchMode = .on
                d.unlockForConfiguration()
            }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    private func startRecordingTimer() {
        recordingSeconds = 0
        recordTimer?.invalidate()
        recordTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.recordingSeconds += 1
        }
    }

    private func stopRecordingTimer() {
        recordTimer?.invalidate()
        recordTimer = nil
        withAnimation(Theme.spring) { isRecording = false }
    }

    // MARK: Toast

    func showToast(_ text: String) {
        toastWork?.cancel()
        withAnimation(Theme.spring) { toast = text }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.3)) { self?.toast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }
}

// MARK: - Movie recording delegate

extension CameraService: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async {
            withAnimation(Theme.spring) { self.isRecording = true }
            self.startRecordingTimer()
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        sessionQueue.async {
            if let d = self.videoInput?.device, d.hasTorch, d.torchMode != .off,
               (try? d.lockForConfiguration()) != nil {
                d.torchMode = .off
                d.unlockForConfiguration()
            }
        }
        DispatchQueue.main.async { self.stopRecordingTimer() }

        var success = error == nil
        if let ns = error as NSError?,
           let finished = ns.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool {
            success = finished
        }
        guard success else {
            DispatchQueue.main.async { self.showToast("Rekaman gagal") }
            return
        }
        PhotoLibrary.videoThumbnail(url: outputFileURL) { img in
            DispatchQueue.main.async {
                if let img {
                    withAnimation(Theme.spring) {
                        self.lastThumbnail = img
                        self.thumbnailID = UUID()
                    }
                }
            }
            PhotoLibrary.saveVideo(outputFileURL) { ok in
                if !ok { DispatchQueue.main.async { self.showToast("Izinkan akses galeri di Pengaturan") } }
            }
        }
    }
}
