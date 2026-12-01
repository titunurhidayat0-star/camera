import SwiftUI
import AVFoundation

struct RootView: View {
    var body: some View {
        CameraScreen()
    }
}

struct CameraScreen: View {
    @StateObject private var camera = CameraService()
    @StateObject private var motion = MotionManager()
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var focusPoint: CGPoint?
    @State private var focusID = UUID()
    @State private var focusLocked = false
    @State private var focusHide: DispatchWorkItem?
    @State private var pinchStart: CGFloat = 1
    @State private var evStart: Float = 0
    @State private var timerSetting: TimerSetting = .off
    @State private var countdown: Int?
    @State private var countdownTimer: Timer?
    @State private var showSettings = false
    @State private var proControl: ProControl?
    @State private var flipAngle: Double = 0
    @State private var appeared = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let isVideo = camera.mode == .video
            let previewH = min(w * (isVideo ? 16.0 / 9.0 : 4.0 / 3.0), geo.size.height)
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()

                preview(width: w, height: previewH)
                    .padding(.top, isVideo ? 0 : 52)

                VStack(spacing: 0) {
                    topBar
                    chipsRow
                    Spacer(minLength: 0)
                    bottomArea(isVideo: isVideo)
                }

                if camera.status == .unauthorized {
                    PermissionView().transition(.opacity)
                }
            }
            .animation(Theme.spring, value: camera.mode)
        }
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showSettings, onDismiss: { camera.applySettings() }) {
            SettingsView(supports48MP: camera.supports48MP)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            Haptics.prepare()
            UIApplication.shared.isIdleTimerDisabled = true
            camera.start()
            motion.start()
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                UIApplication.shared.isIdleTimerDisabled = true
                camera.start(); motion.start()
            case .background:
                UIApplication.shared.isIdleTimerDisabled = false
                camera.stop(); motion.stop(); cancelCountdown()
            default: break
            }
        }
    }

    // MARK: - Preview

    private func preview(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            CameraPreview(
                session: camera.session,
                onTap: { p, d in handleTap(p, d, lock: false) },
                onLongPress: { p, d in handleTap(p, d, lock: true) },
                onPinch: { scale, state in
                    if state == .began { pinchStart = camera.displayZoom }
                    if state == .changed { camera.setZoom(pinchStart * scale, animated: false) }
                },
                onVerticalPan: { dy, state in handleExposureDrag(dy, state) },
                onSwipe: { dir in swipeMode(dir) },
                onHardwareShutter: { shutter() },
                hardwareShutterEnabled: settings.volumeShutter
            )

            if settings.showGrid { GridOverlay() }

            if settings.showLevel, camera.status == .running {
                LevelIndicator(roll: motion.roll, isLevel: motion.isLevel, baseRotation: motion.iconRotation)
            }

            if let p = focusPoint {
                FocusIndicator(locked: focusLocked, ev: camera.proValues.ev)
                    .position(p)
                    .id(focusID)
            }

            if let c = countdown {
                Text("\(c)")
                    .font(.system(size: 120, weight: .thin, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 12)
                    .id(c)
                    .transition(.asymmetric(insertion: .scale(scale: 1.6).combined(with: .opacity),
                                            removal: .scale(scale: 0.6).combined(with: .opacity)))
                    .rotationEffect(.degrees(motion.iconRotation))
            }

            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(camera.isSwitching || camera.status != .running ? 1 : 0)
                .allowsHitTesting(false)

            Color.black
                .opacity(camera.blink ? 0.85 : 0)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: camera.mode == .video ? 0 : 16, style: .continuous))
        .rotation3DEffect(.degrees(flipAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .scaleEffect(appeared ? 1 : 1.06)
        .opacity(camera.status == .running ? 1 : 0.001)
        .onChange(of: camera.status) { s in
            if s == .running { withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { appeared = true } }
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            if camera.hasFlash {
                GlassIcon(system: camera.mode == .video ? (camera.flash == .on ? "flashlight.on.fill" : "flashlight.off.fill") : camera.flash.icon,
                          tint: camera.flash == .off ? .white : Theme.accent,
                          rotation: motion.iconRotation) {
                    camera.flash = camera.mode == .video ? (camera.flash == .on ? .off : .on) : camera.flash.next
                    camera.showToast(flashLabel)
                }
                .transition(.scale.combined(with: .opacity))
            }
            if camera.mode != .video {
                timerButton
            }

            Spacer(minLength: 0)
            centerBadge
            Spacer(minLength: 0)

            if camera.mode == .pro, camera.supportsProRAW {
                Button {
                    Haptics.tap()
                    settings.proRAW.toggle()
                    camera.showToast(settings.proRAW ? "Apple ProRAW aktif (DNG)" : "ProRAW mati")
                } label: {
                    Text("RAW")
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(settings.proRAW ? .black : .white)
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(Capsule().fill(settings.proRAW ? Theme.accent : Color.white.opacity(0.1)))
                        .rotationEffect(.degrees(motion.iconRotation))
                }
                .buttonStyle(PressScale())
                .transition(.scale.combined(with: .opacity))
            }
            if camera.mode != .video, camera.supports48MP {
                Button {
                    Haptics.tap()
                    settings.maxResolution.toggle()
                    camera.showToast(settings.maxResolution ? "Resolusi 48MP aktif" : "Resolusi 12MP")
                } label: {
                    Text(settings.maxResolution ? "48MP" : "12MP")
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(settings.maxResolution ? .black : .white)
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(Capsule().fill(settings.maxResolution ? Theme.accent : Color.white.opacity(0.1)))
                        .rotationEffect(.degrees(motion.iconRotation))
                }
                .buttonStyle(PressScale())
                .transition(.scale.combined(with: .opacity))
            }
            if camera.mode == .video {
                Text("\(settings.video4K ? "4K" : "HD") · \(settings.video60 ? 60 : 30)")
                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .onTapGesture { showSettings = true }
            }
            GlassIcon(system: "slider.horizontal.3", rotation: motion.iconRotation) { showSettings = true }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .opacity(camera.isRecording ? 0.0 : 1)
        .overlay {
            if camera.isRecording { recordingBadge }
        }
        .animation(Theme.spring, value: camera.isRecording)
    }

    private var flashLabel: String {
        if camera.mode == .video { return camera.flash == .on ? "Senter nyala" : "Senter mati" }
        switch camera.flash {
        case .auto: return "Flash otomatis"
        case .on: return "Flash nyala"
        case .off: return "Flash mati"
        }
    }

    private var timerButton: some View {
        Button {
            Haptics.tap()
            timerSetting = timerSetting.next
            camera.showToast(timerSetting == .off ? "Timer mati" : "Timer \(timerSetting.rawValue) detik")
        } label: {
            ZStack {
                Circle().fill(timerSetting == .off ? Color.white.opacity(0.1) : Theme.accent)
                if timerSetting == .off {
                    Image(systemName: "timer").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                } else {
                    Text("\(timerSetting.rawValue)s")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black)
                }
            }
            .frame(width: 40, height: 40)
            .rotationEffect(.degrees(motion.iconRotation))
        }
        .buttonStyle(PressScale())
    }

    @ViewBuilder private var centerBadge: some View {
        Button {
            Haptics.tap()
            settings.smartAuto.toggle()
            camera.showToast(settings.smartAuto ? "Smart Auto aktif" : "Smart Auto mati")
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "wand.and.stars").font(.system(size: 11, weight: .bold))
                Text("AUTO").font(.system(size: 11.5, weight: .heavy)).tracking(1)
            }
            .foregroundStyle(settings.smartAuto ? .black : .white.opacity(0.75))
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(Capsule().fill(settings.smartAuto ? Theme.accent : Color.white.opacity(0.1)))
        }
        .buttonStyle(PressScale())
        .animation(Theme.spring, value: settings.smartAuto)
    }

    private var recordingBadge: some View {
        HStack(spacing: 7) {
            Circle().fill(Theme.record).frame(width: 8, height: 8)
                .modifier(Pulse())
            Text(String(format: "%02d:%02d", camera.recordingSeconds / 60, camera.recordingSeconds % 60))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(Capsule().fill(Theme.record.opacity(0.25)))
        .transition(.scale.combined(with: .opacity))
    }

    // MARK: - Chips

    private var chipsRow: some View {
        VStack(spacing: 6) {
            if let t = camera.toast {
                Text(t)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            HStack(spacing: 6) {
                if camera.macroActive {
                    StatusChip(icon: "camera.macro", text: "Makro")
                        .transition(.scale.combined(with: .opacity))
                }
                if settings.smartAuto, camera.lowLight, camera.mode != .video {
                    StatusChip(icon: "moon.stars.fill", text: "Cahaya rendah · tahan stabil")
                        .transition(.scale.combined(with: .opacity))
                }
                if camera.mode == .pro, !camera.proValues.isAllAuto {
                    StatusChip(icon: "slider.horizontal.below.square.filled.and.square", text: "Manual")
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .padding(.top, 8)
        .animation(Theme.spring, value: camera.toast)
        .allowsHitTesting(false)
    }

    // MARK: - Bottom

    private func bottomArea(isVideo: Bool) -> some View {
        VStack(spacing: 12) {
            if camera.mode == .pro {
                ProPanel(camera: camera, selected: $proControl)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if camera.zoomPresets.count > 1 {
                ZoomBar(presets: camera.zoomPresets, current: camera.displayZoom, rotation: motion.iconRotation) { z in
                    camera.setZoom(z, animated: true)
                }
            }
            ModePicker(selected: camera.mode) { m in changeMode(m) }
                .opacity(camera.isRecording ? 0 : 1)
            HStack {
                ThumbnailButton(image: camera.lastThumbnail, id: camera.thumbnailID, rotation: motion.iconRotation)
                    .opacity(camera.isRecording ? 0 : 1)
                Spacer()
                ShutterButton(mode: camera.mode, isRecording: camera.isRecording) { shutter() }
                Spacer()
                GlassIcon(system: "arrow.triangle.2.circlepath", size: 52, rotation: motion.iconRotation) { flip() }
                    .opacity(camera.isRecording ? 0 : 1)
            }
            .padding(.horizontal, 28)
        }
        .padding(.bottom, 6)
        .padding(.top, 14)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(isVideo ? 0.55 : 0)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    // MARK: - Actions

    private func handleTap(_ p: CGPoint, _ d: CGPoint, lock: Bool) {
        if proControl != nil { withAnimation(Theme.spring) { proControl = nil } }
        focusHide?.cancel()
        focusLocked = lock
        focusID = UUID()
        withAnimation(Theme.snappy) { focusPoint = p }
        camera.focus(at: d, lock: lock)
        if lock { Haptics.success() } else { Haptics.tick() }
        if !lock { scheduleFocusHide() }
    }

    private func scheduleFocusHide() {
        focusHide?.cancel()
        let work = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.35)) { focusPoint = nil }
        }
        focusHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }

    private func handleExposureDrag(_ dy: CGFloat, _ state: UIGestureRecognizer.State) {
        guard focusPoint != nil else { return }
        switch state {
        case .began:
            evStart = camera.proValues.ev
            focusHide?.cancel()
        case .changed:
            let new = evStart - Float(dy / 110)
            let snapped = (new * 10).rounded() / 10
            if snapped != camera.proValues.ev { Haptics.tick() }
            camera.setExposureBias(snapped)
        default:
            if !focusLocked { scheduleFocusHide() }
        }
    }

    private func swipeMode(_ dir: Int) {
        let all = CaptureMode.allCases
        guard let i = all.firstIndex(of: camera.mode) else { return }
        let ni = i - dir
        guard all.indices.contains(ni) else { return }
        changeMode(all[ni])
    }

    private func changeMode(_ m: CaptureMode) {
        guard m != camera.mode, !camera.isRecording else { return }
        Haptics.tick()
        cancelCountdown()
        proControl = nil
        focusPoint = nil
        camera.setMode(m)
    }

    private func flip() {
        withAnimation(.easeIn(duration: 0.15)) { flipAngle = 90 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            camera.flipCamera()
            flipAngle = -90
            focusPoint = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { flipAngle = 0 }
            }
        }
    }

    private func shutter() {
        if camera.mode == .video {
            camera.toggleRecording(orientation: motion.videoOrientation)
            return
        }
        if countdown != nil { cancelCountdown(); Haptics.warning(); return }
        if timerSetting == .off {
            camera.capturePhoto(orientation: motion.videoOrientation)
        } else {
            startCountdown(timerSetting.rawValue)
        }
    }

    private func startCountdown(_ seconds: Int) {
        withAnimation(Theme.spring) { countdown = seconds }
        Haptics.tick()
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            guard let c = countdown else { t.invalidate(); return }
            if c <= 1 {
                t.invalidate()
                withAnimation(Theme.spring) { countdown = nil }
                camera.capturePhoto(orientation: motion.videoOrientation)
            } else {
                Haptics.tick()
                withAnimation(Theme.spring) { countdown = c - 1 }
            }
        }
    }

    private func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        if countdown != nil { withAnimation(Theme.spring) { countdown = nil } }
    }
}

struct Pulse: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .opacity(on ? 0.3 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

struct PermissionView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Image("LaunchLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                Text("Izinkan akses kamera")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text("Lumora butuh kamera untuk memotret dan merekam. Aktifkan di Pengaturan.")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Text("Buka Pengaturan")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 26).padding(.vertical, 13)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(PressScale())
                .padding(.top, 6)
            }
        }
    }
}
