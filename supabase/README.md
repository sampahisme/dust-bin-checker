# Panduan Setup Supabase (Langkah Awal)

## 1. Pastikan Project Supabase Siap
- Region yang disarankan: **Southeast Asia (Singapore)**.
- Buka **SQL Editor** di dashboard Supabase Anda.

## 2. Jalankan Skrip Migrasi Secara Berurutan
Copy-paste isi file berikut ke **SQL Editor** lalu klik **Run** satu per satu:
1. [01_schema.sql](migrations/01_schema.sql) — Membuat tabel (`groups`, `users`, `user_devices`, `device_requests`, `bins`, `pickup_logs`), trigger batas 2 device, trigger status `damaged` & `repair_status`, serta fungsi RPC login device.
2. [02_rls.sql](migrations/02_rls.sql) — Mengaktifkan Row Level Security (RLS) dan fungsi `approve_device_request` khusus Admin.
3. [03_storage.sql](migrations/03_storage.sql) — Membuat bucket storage `bin-photos` (limit 1 MB/file).
4. [04_seed.sql](migrations/04_seed.sql) — Mengisi 8 kelompok awal dan 100 kode QR `BIN-001` s/d `BIN-100` berstatus `unregistered`. *(Sesuaikan nama kelompok/plat nomor jika perlu).*

## 3. Buat Akun Admin Pertama
Karena login menggunakan **NIP** (dipetakan ke email internal `<nip>@bin-app.local` di Supabase Auth):
1. Buka **Authentication → Users → Add user → Create new user**.
2. Isi Email: `admin01@bin-app.local` (ganti `admin01` dengan NIP admin) dan Password pilihan Anda, lalu centang **Auto Confirm User**.
3. Salin **User UID** yang baru terbentuk, lalu jalankan di **SQL Editor**:
```sql
insert into public.users (id, nip, full_name, role, is_active)
values (
  'PASTE-UUID-USER-DISINI',
  'admin01',
  'Administrator Utama',
  'admin',
  true
);
```

## 4. Ambil Kredensial API untuk Web Dashboard & Flutter
Buka **Project Settings → API**, lalu catat:
- **Project URL** (`https://xxxx.supabase.co`) https://bcphxzxexbowkrwrkkdh.supabase.co
- **anon / public key** sb_publishable_ZRcCeP1Uh6WBsPmGbu75tA_OPRetKdw
