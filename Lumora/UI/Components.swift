import SwiftUI

// MARK: - Shutter

struct ShutterButton: View {
    let mode: CaptureMode
    let isRecording: Bool
    let action: () -> Void
    @State private var pressed = false

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.white, lineWidth: 4.5)
                .frame(width: 80, height: 80)
            inner
        }
        .frame(width: 84, height: 84)
        .contentShape(Circle())
        .scaleEffect(pressed ? 0.92 : 1)
        .animation(Theme.snappy, value: pressed)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true } }
                .onEnded { _ in pressed = false; action() }
        )
        .accessibilityLabel(mode == .video ? (isRecording ? "Berhenti" : "Rekam") : "Ambil foto")
    }

    @ViewBuilder private var inner: some View {
        if mode == .video {
            RoundedRectangle(cornerRadius: isRecording ? 8 : 33, style: .continuous)
                .fill(Theme.record)
                .frame(width: isRecording ? 32 : 66, height: isRecording ? 32 : 66)
                .animation(Theme.spring, value: isRecording)
        } else {
            Circle()
                .fill(mode == .pro ? Theme.accent : Color.white)
                .frame(width: pressed ? 60 : 66, height: pressed ? 60 : 66)
        }
    }
}

// MARK: - Glass icon button

struct GlassIcon: View {
    let system: String
    var tint: Color = .white
    var size: CGFloat = 40
    var rotation: Double = 0
    var active: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            Image(systemName: system)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(active ? Color.black : tint)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.1)))
                )
                .rotationEffect(.degrees(rotation))
                .animation(Theme.spring, value: rotation)
        }
        .buttonStyle(PressScale())
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}

// MARK: - Status chip

struct StatusChip: View {
    let icon: String
    let text: String
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
            Text(text).font(.system(size: 12, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(.black.opacity(0.45)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.8))
    }
}

// MARK: - Zoom selector

struct ZoomBar: View {
    let presets: [CGFloat]
    let current: CGFloat
    var rotation: Double = 0
    let select: (CGFloat) -> Void

    private var activePreset: CGFloat? {
        presets.last(where: { current >= $0 * 0.97 })
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.self) { p in
                let isActive = activePreset == p
                Button {
                    Haptics.tick()
                    select(p)
                } label: {
                    Text(isActive ? label(for: current) + "×" : Format.zoom(p))
                        .font(.system(size: isActive ? 12.5 : 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isActive ? Theme.accent : .white)
                        .frame(width: isActive ? 40 : 32, height: isActive ? 40 : 32)
                        .background(Circle().fill(Color.black.opacity(isActive ? 0.55 : 0.35)))
                        .rotationEffect(.degrees(rotation))
                }
                .buttonStyle(PressScale())
            }
        }
        .padding(5)
        .background(Capsule().fill(Color.black.opacity(0.25)))
        .animation(Theme.spring, value: activePreset)
        .animation(Theme.spring, value: rotation)
    }

    private func label(for z: CGFloat) -> String { Format.zoom(z) }
}

// MARK: - Mode picker (slides like film)

struct ModePicker: View {
    let selected: CaptureMode
    let select: (CaptureMode) -> Void
    private let itemWidth: CGFloat = 78

    var body: some View {
        let idx = CGFloat(CaptureMode.allCases.firstIndex(of: selected) ?? 1)
        let mid = CGFloat(CaptureMode.allCases.count - 1) / 2
        HStack(spacing: 0) {
            ForEach(CaptureMode.allCases) { m in
                Button {
                    select(m)
                } label: {
                    Text(m.rawValue)
                        .font(.system(size: 13.5, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(m == selected ? Theme.accent : Color.white.opacity(0.7))
                        .frame(width: itemWidth, height: 32)
                }
                .buttonStyle(.plain)
            }
        }
        .offset(x: (mid - idx) * itemWidth)
        .animation(Theme.spring, value: selected)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .mask(
            LinearGradient(colors: [.clear, .black, .black, .black, .clear],
                           startPoint: .leading, endPoint: .trailing)
        )
    }
}

// MARK: - Thumbnail

struct ThumbnailButton: View {
    let image: UIImage?
    let id: UUID
    var rotation: Double = 0

    var body: some View {
        Button {
            Haptics.tap()
            if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .id(id)
                        .transition(.asymmetric(insertion: .scale(scale: 0.4).combined(with: .opacity),
                                                removal: .opacity))
                }
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
            }
            .frame(width: 52, height: 52)
            .rotationEffect(.degrees(rotation))
            .animation(Theme.spring, value: rotation)
        }
        .buttonStyle(PressScale())
    }
}

// MARK: - Overlays

struct GridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            Path { p in
                let w = geo.size.width, h = geo.size.height
                for i in 1...2 {
                    let x = w * CGFloat(i) / 3, y = h * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h))
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y))
                }
            }
            .stroke(Color.white.opacity(0.22), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }
}

struct LevelIndicator: View {
    let roll: Double
    let isLevel: Bool
    let baseRotation: Double

    var body: some View {
        let color: Color = isLevel ? Theme.accent : .white.opacity(0.85)
        ZStack {
            // fixed reference ticks (aligned to the device)
            HStack(spacing: 92) {
                Capsule().frame(width: 14, height: 1.5)
                Capsule().frame(width: 14, height: 1.5)
            }
            .foregroundStyle(color.opacity(0.9))
            .rotationEffect(.degrees(baseRotation))
            // moving horizon line (world aligned)
            Capsule()
                .fill(color)
                .frame(width: isLevel ? 92 : 72, height: isLevel ? 2 : 1.5)
                .rotationEffect(.radians(-roll))
        }
        .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.85), value: roll)
        .animation(Theme.spring, value: isLevel)
        .allowsHitTesting(false)
    }
}

struct FocusIndicator: View {
    let locked: Bool
    let ev: Float
    @State private var appear = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(Theme.accent, lineWidth: 1.3)
                .frame(width: 74, height: 74)
                .overlay(alignment: .top) {
                    Rectangle().fill(Theme.accent).frame(width: 1.3, height: 6)
                }
            VStack(spacing: 3) {
                Rectangle().fill(Theme.accent.opacity(0.6)).frame(width: 1, height: 22)
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .offset(y: CGFloat(-ev) * 10)
                Rectangle().fill(Theme.accent.opacity(0.6)).frame(width: 1, height: 22)
            }
        }
        .overlay(alignment: .top) {
            if locked {
                Text("KUNCI AE/AF")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Theme.accent))
                    .offset(y: -28)
                    .fixedSize()
            }
        }
        .scaleEffect(appear ? 1 : 1.45)
        .opacity(appear ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.3, dampingFraction: 0.62)) { appear = true } }
        .allowsHitTesting(false)
    }
}

// MARK: - Ruler dial (PRO)

struct RulerDial: View {
    @Binding var value: Double        // normalized 0...1
    var ticks: Int = 60
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var start: Double?
    private let spacing: CGFloat = 9

    var body: some View {
        GeometryReader { geo in
            let total = CGFloat(ticks) * spacing
            Canvas { ctx, size in
                let mid = size.width / 2
                let offset = CGFloat(value) * total
                for i in 0...ticks {
                    let x = mid + CGFloat(i) * spacing - offset
                    guard x > -2, x < size.width + 2 else { continue }
                    let major = i % 5 == 0
                    let h: CGFloat = major ? 18 : 10
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: size.height / 2 - h / 2))
                    p.addLine(to: CGPoint(x: x, y: size.height / 2 + h / 2))
                    ctx.stroke(p, with: .color(.white.opacity(major ? 0.9 : 0.4)), lineWidth: major ? 1.4 : 1)
                }
            }
            .overlay {
                Capsule().fill(Theme.accent).frame(width: 2.5, height: 30)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if start == nil { start = value; onEditingChanged(true) }
                        let nv = ((start ?? value) - Double(g.translation.width / total)).clamped(0, 1)
                        if Int(nv * Double(ticks)) != Int(value * Double(ticks)) { Haptics.tick() }
                        value = nv
                    }
                    .onEnded { _ in start = nil; onEditingChanged(false) }
            )
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 40)
        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .leading, endPoint: .trailing))
    }
}
