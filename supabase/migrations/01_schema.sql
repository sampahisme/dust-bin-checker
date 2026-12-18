-- ================================================================
-- 01_schema.sql
-- Skema Database Sistem Manajemen Aset & Monitoring Bin Sampah
-- Target: Supabase PostgreSQL
-- ================================================================

create extension if not exists pgcrypto;

-- 1. Tabel Kelompok / Armada
create table if not exists public.groups (
    id uuid primary key default gen_random_uuid(),
    group_name text not null unique,
    vehicle_plate text,
    route_area text,
    driver_only boolean not null default false,
    created_at timestamptz not null default now()
);

-- 2. Tabel Users (Driver & Admin, terhubung ke Supabase Auth)
-- Login menggunakan NIP sebagai username (email internal: <nip>@bin-app.local)
create table if not exists public.users (
    id uuid primary key references auth.users(id) on delete cascade,
    nip text not null unique,
    full_name text not null,
    role text not null check (role in ('driver', 'admin')),
    group_id uuid references public.groups(id) on delete set null,
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_users_nip on public.users(nip);
create index if not exists idx_users_group_id on public.users(group_id);

-- 3. Tabel Perangkat Terdaftar (Maksimal 2 device aktif per akun)
create table if not exists public.user_devices (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id) on delete cascade,
    device_id text not null,
    device_model text,
    is_active boolean not null default true,
    registered_at timestamptz not null default now(),
    unique (user_id, device_id)
);

create index if not exists idx_user_devices_user_active
    on public.user_devices(user_id, is_active);

-- 4. Tabel Permohonan Ganti Perangkat (Hanya diproses oleh Admin)
create table if not exists public.device_requests (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id) on delete cascade,
    new_device_id text not null,
    new_device_model text,
    replace_device_id uuid references public.user_devices(id) on delete set null,
    reason text,
    status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
    reviewed_by uuid references public.users(id) on delete set null,
    reviewed_at timestamptz,
    created_at timestamptz not null default now()
);

create index if not exists idx_device_requests_status
    on public.device_requests(status, created_at desc);

-- 5. Tabel Master Aset Bin Sampah
-- Catatan: status 'damaged' tetap bisa di-scan untuk pengangkutan;
-- repair_status melacak tindak lanjut perbaikan.
create table if not exists public.bins (
    id uuid primary key default gen_random_uuid(),
    qr_code text not null unique,
    status text not null default 'unregistered'
        check (status in ('unregistered', 'active', 'damaged', 'missing')),
    repair_status text
        check (repair_status in ('on_review', 'penanganan', 'selesai_ditangani')),
    group_id uuid references public.groups(id) on delete set null,
    latitude double precision,
    longitude double precision,
    color text,
    capacity text,
    district text,
    landmark text,
    asset_photo_url text,
    registered_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_bins_qr_code on public.bins(qr_code);
create index if not exists idx_bins_group_id on public.bins(group_id);
create index if not exists idx_bins_status on public.bins(status);

-- 6. Tabel Log Pengangkutan Harian
create table if not exists public.pickup_logs (
    id uuid primary key default gen_random_uuid(),
    bin_id uuid not null references public.bins(id) on delete restrict,
    driver_id uuid not null references public.users(id) on delete restrict,
    group_id uuid references public.groups(id) on delete set null,
    scanned_at timestamptz not null default now(),
    scan_latitude double precision,
    scan_longitude double precision,
    distance_meters double precision,
    is_out_of_range boolean not null default false,
    is_cross_route boolean not null default false,
    note text,
    photo_url text,
    quick_tags text[] not null default '{}',
    is_offline_sync boolean not null default false,
    synced_at timestamptz not null default now()
);

create index if not exists idx_pickup_logs_bin_scanned
    on public.pickup_logs(bin_id, scanned_at desc);
create index if not exists idx_pickup_logs_driver_scanned
    on public.pickup_logs(driver_id, scanned_at desc);
create index if not exists idx_pickup_logs_group_scanned
    on public.pickup_logs(group_id, scanned_at desc);

-- ================================================================
-- TRIGGERS & FUNCTIONS
-- ================================================================

-- Update kolom updated_at otomatis
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists trg_users_updated_at on public.users;
create trigger trg_users_updated_at
    before update on public.users
    for each row execute function public.set_updated_at();

drop trigger if exists trg_bins_updated_at on public.bins;
create trigger trg_bins_updated_at
    before update on public.bins
    for each row execute function public.set_updated_at();

-- Batasi maksimal 2 device aktif per user
create or replace function public.enforce_max_two_active_devices()
returns trigger
language plpgsql
as $$
declare
    active_count integer;
begin
    if new.is_active then
        select count(*)
        into active_count
        from public.user_devices
        where user_id = new.user_id
          and is_active = true
          and id <> coalesce(new.id, '00000000-0000-0000-0000-000000000000'::uuid);

        if active_count >= 2 then
            raise exception 'Akun sudah mencapai batas maksimal 2 perangkat aktif. Ajukan ganti perangkat ke Admin.';
        end if;
    end if;
    return new;
end;
$$;

drop trigger if exists trg_max_two_devices on public.user_devices;
create trigger trg_max_two_devices
    before insert or update on public.user_devices
    for each row execute function public.enforce_max_two_active_devices();

-- Otomatis tandai bin 'damaged' + repair_status 'on_review' jika tag 'Bin Rusak' dipilih
create or replace function public.handle_pickup_bin_damage()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if 'Bin Rusak' = any(new.quick_tags) then
        update public.bins
        set status = 'damaged',
            repair_status = case
                when repair_status = 'penanganan' then 'penanganan'
                else 'on_review'
            end
        where id = new.bin_id;
    end if;
    return new;
end;
$$;

drop trigger if exists trg_pickup_bin_damage on public.pickup_logs;
create trigger trg_pickup_bin_damage
    after insert on public.pickup_logs
    for each row execute function public.handle_pickup_bin_damage();

-- Otomatis kembalikan status bin ke 'active' saat repair_status = 'selesai_ditangani'
create or replace function public.handle_bin_repair_completed()
returns trigger
language plpgsql
as $$
begin
    if new.repair_status = 'selesai_ditangani'
       and old.repair_status is distinct from 'selesai_ditangani' then
        new.status = 'active';
    end if;
    return new;
end;
$$;

drop trigger if exists trg_bin_repair_completed on public.bins;
create trigger trg_bin_repair_completed
    before update on public.bins
    for each row execute function public.handle_bin_repair_completed();

-- RPC: Cek & daftarkan perangkat saat login (otomatis jika slot < 2)
create or replace function public.check_or_register_device(
    p_device_id text,
    p_device_model text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_existing record;
    v_active_count integer;
begin
    if v_user_id is null then
        return jsonb_build_object('allowed', false, 'reason', 'UNAUTHENTICATED');
    end if;

    select * into v_existing
    from public.user_devices
    where user_id = v_user_id and device_id = p_device_id;

    if found then
        if v_existing.is_active then
            return jsonb_build_object('allowed', true, 'status', 'REGISTERED');
        else
            return jsonb_build_object('allowed', false, 'reason', 'DEVICE_DEACTIVATED');
        end if;
    end if;

    select count(*) into v_active_count
    from public.user_devices
    where user_id = v_user_id and is_active = true;

    if v_active_count < 2 then
        insert into public.user_devices(user_id, device_id, device_model, is_active)
        values (v_user_id, p_device_id, p_device_model, true);

        return jsonb_build_object('allowed', true, 'status', 'NEWLY_REGISTERED');
    end if;

    return jsonb_build_object(
        'allowed', false,
        'reason', 'MAX_DEVICES_REACHED',
        'active_count', v_active_count
    );
end;
$$;
