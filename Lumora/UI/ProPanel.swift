import SwiftUI

/// Manual controls: chips row + ruler dial for the selected control.
struct ProPanel: View {
    @ObservedObject var camera: CameraService
    @Binding var selected: ProControl?

    var body: some View {
        VStack(spacing: 8) {
            if let sel = selected {
                HStack(spacing: 10) {
                    RulerDial(value: binding(for: sel), ticks: ticks(for: sel))
                    Button {
                        Haptics.tap()
                        camera.resetPro(sel)
                    } label: {
                        Text("A")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(isAuto(sel) ? .black : Theme.accent)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(isAuto(sel) ? Theme.accent : Color.white.opacity(0.1)))
                    }
                    .buttonStyle(PressScale())
                }
                .padding(.horizontal, 14)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: 6) {
                ForEach(ProControl.allCases) { c in
                    chip(c)
                }
            }
        }
        .animation(Theme.spring, value: selected)
    }

    private func chip(_ c: ProControl) -> some View {
        let isSel = selected == c
        let manual = !isAuto(c)
        return Button {
            Haptics.tick()
            selected = isSel ? nil : c
        } label: {
            VStack(spacing: 2) {
                Text(c.rawValue)
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(isSel ? Theme.accent : .white.opacity(0.55))
                Text(valueText(c))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(manual ? Theme.accent : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 64, height: 42)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSel ? Color.white.opacity(0.16) : Color.black.opacity(0.4))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isSel ? Theme.accent.opacity(0.6) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(PressScale())
    }

    // MARK: value helpers

    private func isAuto(_ c: ProControl) -> Bool {
        let v = camera.proValues
        switch c {
        case .ev: return v.ev == 0
        case .iso: return v.iso == nil
        case .shutter: return v.shutter == nil
        case .wb: return v.kelvin == nil
        case .focus: return v.focus == nil
        }
    }

    private func valueText(_ c: ProControl) -> String {
        let v = camera.proValues, r = camera.readout
        switch c {
        case .ev: return Format.ev(v.ev)
        case .iso: return "\(Int((v.iso ?? r.iso).rounded()))"
        case .shutter: return Format.shutter(v.shutter ?? r.shutter)
        case .wb: return "\(Int(((v.kelvin ?? r.kelvin) / 50).rounded() * 50))K"
        case .focus:
            let f = v.focus ?? r.lensPosition
            return v.focus == nil ? "AF" : String(format: "%.2f", f)
        }
    }

    private func ticks(_ c: ProControl) -> Int { ticks(for: c) }
    private func ticks(for c: ProControl) -> Int {
        switch c {
        case .ev: return 60
        case .iso, .shutter: return 50
        case .wb: return 55
        case .focus: return 50
        }
    }

    private func logNorm(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        guard hi > lo, lo > 0 else { return 0 }
        return ((log(x) - log(lo)) / (log(hi) - log(lo))).clamped(0, 1)
    }

    private func logDenorm(_ n: Double, _ lo: Double, _ hi: Double) -> Double {
        exp(log(lo) + n * (log(hi) - log(lo)))
    }

    private func binding(for c: ProControl) -> Binding<Double> {
        let rg = camera.proRanges
        return Binding(
            get: {
                let v = camera.proValues, r = camera.readout
                switch c {
                case .ev:
                    return Double((v.ev - rg.evMin) / max(rg.evMax - rg.evMin, 0.01))
                case .iso:
                    return logNorm(Double(v.iso ?? max(r.iso, rg.isoMin)), Double(rg.isoMin), Double(rg.isoMax))
                case .shutter:
                    return logNorm(v.shutter ?? max(r.shutter, rg.shutterMin), rg.shutterMin, rg.shutterMax)
                case .wb:
                    return Double(((v.kelvin ?? r.kelvin) - 2500) / 5500).clamped(0, 1)
                case .focus:
                    return Double(v.focus ?? r.lensPosition)
                }
            },
            set: { n in
                switch c {
                case .ev:
                    let ev = rg.evMin + Float(n) * (rg.evMax - rg.evMin)
                    camera.proValues.ev = (ev * 10).rounded() / 10
                case .iso:
                    camera.proValues.iso = Float(logDenorm(n, Double(rg.isoMin), Double(rg.isoMax)))
                case .shutter:
                    camera.proValues.shutter = logDenorm(n, rg.shutterMin, rg.shutterMax)
                case .wb:
                    camera.proValues.kelvin = 2500 + Float(n) * 5500
                case .focus:
                    camera.proValues.focus = Float(n)
                }
                camera.applyPro()
            }
        )
    }
}
