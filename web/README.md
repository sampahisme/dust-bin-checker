# Web Dashboard Monitoring Bin Sampah

Dashboard admin berbasis HTML/JS murni (ringan untuk HP *low-end* dan siap di-host gratis di GitHub Pages / Netlify / Vercel).

## Fitur
- **Login Admin via NIP** (dipetakan ke `<nip>@bin-app.local`).
- **Peta Monitoring (Leaflet.js)** dengan filter kelompok & status bin.
- **Riwayat Pengangkutan & Export CSV** (filter tanggal, kelompok, dan flag `>50m`, `Lintas Rute`, `Bin Rusak`, `Offline Sync`).
- **Manajemen Aset Bin & Tindak Lanjut Kerusakan** (`on_review` → `penanganan` → `selesai_ditangani`).
- **Approval Ganti Perangkat** (maksimal 2 device aktif per akun, pergantian hanya oleh Admin).
- **Generator & Cetak Batch QR Code** (`BIN-001` dst.).

## Cara Menjalankan Lokal
1. Salin `config.example.js` menjadi `config.js` lalu isi `SUPABASE_URL` dan `SUPABASE_ANON_KEY` (atau langsung isi lewat menu **Pengaturan Koneksi Supabase** di halaman login).
2. Jalankan static server sederhana dari folder `web/`, misalnya:
```bash
npx serve .
```
atau dengan Python:
```bash
python -m http.server 8080
```
3. Buka `http://localhost:8080` di browser.
