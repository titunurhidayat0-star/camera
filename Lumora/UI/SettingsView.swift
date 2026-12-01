import SwiftUI

struct SettingsView: View {
    @ObservedObject private var s = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    let supports48MP: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("wand.and.stars", "Smart Auto", $s.smartAuto)
                    row("camera.macro", "Auto Makro", $s.autoMacro)
                } header: {
                    Text("Otomatis")
                } footer: {
                    Text("Smart Auto mengatur fokus, eksposur, white balance, HDR, flash, dan resolusi secara otomatis. Saat cahaya rendah, foto diambil 12MP agar noise lebih sedikit.")
                }

                Section("Foto") {
                    row("square.resize.up", supports48MP ? "Resolusi Maks 48MP" : "Resolusi Maks (tidak tersedia)", $s.maxResolution)
                        .disabled(!supports48MP)
                    row("photo", "Format HEIF (hemat ruang)", $s.heif)
                    row("person.crop.square", "Mirror kamera depan", $s.mirrorFront)
                    row("r.square", "Apple ProRAW di mode PRO", $s.proRAW)
                }

                Section("Video") {
                    row("4k.tv", "Rekam 4K", $s.video4K)
                    row("speedometer", "60 fps", $s.video60)
                    row("gyroscope", "Stabilisasi sinematik", $s.stabilization)
                }

                Section("Tampilan & Kontrol") {
                    row("grid", "Grid", $s.showGrid)
                    row("level", "Level horizon", $s.showLevel)
                    row("iphone.radiowaves.left.and.right", "Getaran haptik", $s.haptics)
                    row("speaker.wave.2", "Tombol volume = shutter", $s.volumeShutter)
                }

                Section {
                    HStack {
                        Text("Versi")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Lumora · dibuat khusus untuk iPhone 14 Pro")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(white: 0.07))
            .navigationTitle("Pengaturan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Selesai") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
    }

    private func row(_ icon: String, _ title: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(Theme.accent)
            }
        }
        .onChange(of: binding.wrappedValue) { _ in Haptics.tick() }
    }
}
