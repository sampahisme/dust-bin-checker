# Aplikasi Mobile Flutter (Driver & Admin/Surveyor)

Aplikasi Android 1 APK untuk:
- **Login via NIP** (`<nip>@bin-app.local`) dengan penguncian **maksimal 2 perangkat aktif** per akun (penggantian perangkat hanya oleh Admin).
- **Admin / Surveyor**: Scan QR `unregistered` → isi detail aset bin (GPS otomatis, kelompok, warna, kapasitas, kelurahan, patokan, foto awal).
- **Driver (3-Tap Flow & Offline-First)**:
  1. Buka aplikasi langsung tampil kamera scanner QR + indikator antrean offline.
  2. Scan QR → validasi cooldown 2 jam lokal, validasi jarak GPS ~50 m (tetap boleh scan dengan flag), validasi rute kelompok (tetap boleh scan dengan flag + catatan) → otomatis buka kamera foto.
  3. Pilih Quick-Tag multi-pilih (`Normal/Bersih`, `Volume Meluber`, `Akses Terhalang`, `Bin Rusak`) + catatan opsional → foto diberi watermark & dikompresi ~150 KB → simpan ke antrean SQLite & sinkron otomatis saat online.

## Cara Build APK Tanpa Flutter Lokal (GitHub Actions)
1. Push repository ini ke GitHub.
2. Di GitHub repo → **Settings → Secrets and variables → Actions**, tambahkan:
   - `SUPABASE_URL`
   - `SUPABASE_ANON_KEY`
3. Buka tab **Actions → Build Android APK → Run workflow**.
4. Setelah selesai, unduh file `app-release.apk` dari bagian **Artifacts**.

## Cara Menjalankan Lokal (Jika Flutter SDK Sudah Terpasang)
```bash
cd mobile
flutter create . --platforms=android --project-name monitoring_bin_sampah
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://xxxx.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_KEY
```
