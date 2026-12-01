# Lumora — Kamera Native untuk iPhone 14 Pro

Aplikasi kamera native (SwiftUI + AVFoundation), tanpa web view.

## Fitur
- **Smart Auto**: AF/AE/AWB kontinu, HDR otomatis, Deep Fusion (prioritas kualitas), flash auto, deteksi cahaya rendah
- **Resolusi pintar**: 48MP saat terang, 12MP saat gelap (noise lebih rendah)
- **Auto Makro**: pindah otomatis ke ultra-wide saat objek dekat
- **Zero shutter lag** + responsive capture (iOS 17+)
- Lensa **0.5× · 1× · 2× · 3×**, pinch zoom halus hingga 25×
- **PRO**: EV, ISO, shutter, white balance (Kelvin), fokus manual dengan dial haptik
- **Apple ProRAW** (DNG, hingga 48MP) di mode PRO
- Layar tidak auto-lock saat kamera terbuka
- **Video** 4K/1080p, 30/60 fps, HEVC, stabilisasi sinematik, senter
- Tap fokus, tahan untuk **kunci AE/AF**, geser vertikal untuk eksposur
- Geser kiri/kanan di preview untuk ganti mode
- **Tombol volume = shutter** (iOS 17.2+)
- Level horizon, grid, timer 3/10 dtk, ikon berputar mengikuti orientasi

## Build
Setiap push ke `main` → GitHub Actions membuat `Lumora.ipa` (unsigned) di tab **Actions** (artifact) dan **Releases**.

## Instal dengan Scarlet
1. Buka **Releases** → unduh `Lumora.ipa` terbaru.
2. Buka Scarlet → impor IPA → Install.
3. Buka Lumora, izinkan Kamera, Mikrofon, dan Foto.

Minimal iOS 16.
