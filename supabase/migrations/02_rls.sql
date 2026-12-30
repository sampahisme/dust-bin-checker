-- ================================================================
-- 02_rls.sql
-- Row Level Security (RLS) Policies, Grants & Admin RPC
-- ================================================================

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on table public.groups to authenticated;
grant select, insert, update, delete on table public.users to authenticated;
grant select, insert, update, delete on table public.user_devices to authenticated;
grant select, insert, update, delete on table public.device_requests to authenticated;
grant select, insert, update, delete on table public.bins to authenticated;
grant select, insert, update, delete on table public.pickup_logs to authenticated;

alter table public.groups enable row level security;
alter table public.users enable row level security;
alter table public.user_devices enable row level security;
alter table public.device_requests enable row level security;
alter table public.bins enable row level security;
alter table public.pickup_logs enable row level security;

-- Helper: cek apakah user saat ini adalah admin aktif
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select exists (
        select 1
        from public.users
        where id = auth.uid()
          and role = 'admin'
          and is_active = true
    );
$$;

-- ----------------------------------------------------------------
-- 1. groups
-- ----------------------------------------------------------------
drop policy if exists "groups_select_auth" on public.groups;
create policy "groups_select_auth"
    on public.groups for select
    to authenticated
    using (true);

drop policy if exists "groups_admin_all" on public.groups;
create policy "groups_admin_all"
    on public.groups for all
    to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- ----------------------------------------------------------------
-- 2. users
-- ----------------------------------------------------------------
drop policy if exists "users_select_own_or_admin" on public.users;
create policy "users_select_own_or_admin"
    on public.users for select
    to authenticated
    using (id = auth.uid() or public.is_admin());

drop policy if exists "users_admin_all" on public.users;
create policy "users_admin_all"
    on public.users for all
    to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- ----------------------------------------------------------------
-- 3. user_devices (Hanya Admin yang boleh ubah/hapus/ganti device)
-- ----------------------------------------------------------------
drop policy if exists "user_devices_select_own_or_admin" on public.user_devices;
create policy "user_devices_select_own_or_admin"
    on public.user_devices for select
    to authenticated
    using (user_id = auth.uid() or public.is_admin());

drop policy if exists "user_devices_admin_all" on public.user_devices;
create policy "user_devices_admin_all"
    on public.user_devices for all
    to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- ----------------------------------------------------------------
-- 4. device_requests
-- ----------------------------------------------------------------
drop policy if exists "device_requests_select_own_or_admin" on public.device_requests;
create policy "device_requests_select_own_or_admin"
    on public.device_requests for select
    to authenticated
    using (user_id = auth.uid() or public.is_admin());

drop policy if exists "device_requests_insert_own" on public.device_requests;
create policy "device_requests_insert_own"
    on public.device_requests for insert
    to authenticated
    with check (user_id = auth.uid() and status = 'pending');

drop policy if exists "device_requests_admin_update_delete" on public.device_requests;
create policy "device_requests_admin_update_delete"
    on public.device_requests for update
    to authenticated
    using (public.is_admin())
    with check (public.is_admin());

drop policy if exists "device_requests_admin_delete" on public.device_requests;
create policy "device_requests_admin_delete"
    on public.device_requests for delete
    to authenticated
    using (public.is_admin());

-- ----------------------------------------------------------------
-- 5. bins
-- ----------------------------------------------------------------
drop policy if exists "bins_select_auth" on public.bins;
create policy "bins_select_auth"
    on public.bins for select
    to authenticated
    using (true);

drop policy if exists "bins_admin_all" on public.bins;
create policy "bins_admin_all"
    on public.bins for all
    to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- ----------------------------------------------------------------
-- 6. pickup_logs
-- ----------------------------------------------------------------
drop policy if exists "pickup_logs_select_own_or_admin" on public.pickup_logs;
create policy "pickup_logs_select_own_or_admin"
    on public.pickup_logs for select
    to authenticated
    using (driver_id = auth.uid() or public.is_admin());

drop policy if exists "pickup_logs_insert_own" on public.pickup_logs;
create policy "pickup_logs_insert_own"
    on public.pickup_logs for insert
    to authenticated
    with check (driver_id = auth.uid());

drop policy if exists "pickup_logs_admin_all" on public.pickup_logs;
create policy "pickup_logs_admin_all"
    on public.pickup_logs for all
    to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- ----------------------------------------------------------------
-- ADMIN RPC: Approve / Reject Permohonan Ganti Perangkat
-- ----------------------------------------------------------------
create or replace function public.approve_device_request(
    p_request_id uuid,
    p_replace_device_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_req record;
    v_target_replace uuid;
    v_active_count integer;
begin
    if not public.is_admin() then
        raise exception 'Hanya admin yang dapat menyetujui permohonan ganti perangkat.';
    end if;

    select * into v_req
    from public.device_requests
    where id = p_request_id
    for update;

    if not found then
        raise exception 'Permohonan tidak ditemukan.';
    end if;

    if v_req.status <> 'pending' then
        raise exception 'Permohonan sudah diproses (%).', v_req.status;
    end if;

    v_target_replace := coalesce(p_replace_device_id, v_req.replace_device_id);

    -- Jika ada device lama yang dipilih untuk diganti, nonaktifkan dulu
    if v_target_replace is not null then
        update public.user_devices
        set is_active = false
        where id = v_target_replace
          and user_id = v_req.user_id;
    else
        -- Jika belum ada pilihan dan slot penuh (>=2), nonaktifkan yang paling lama
        select count(*) into v_active_count
        from public.user_devices
        where user_id = v_req.user_id and is_active = true;

        if v_active_count >= 2 then
            update public.user_devices
            set is_active = false
            where id = (
                select id from public.user_devices
                where user_id = v_req.user_id and is_active = true
                order by registered_at asc
                limit 1
            );
        end if;
    end if;

    -- Aktifkan atau daftarkan device baru
    insert into public.user_devices(user_id, device_id, device_model, is_active)
    values (v_req.user_id, v_req.new_device_id, v_req.new_device_model, true)
    on conflict (user_id, device_id)
    do update set is_active = true, device_model = excluded.device_model, registered_at = now();

    update public.device_requests
    set status = 'approved',
        replace_device_id = v_target_replace,
        reviewed_by = auth.uid(),
        reviewed_at = now()
    where id = p_request_id;

    return jsonb_build_object('ok', true, 'status', 'approved');
end;
$$;

grant execute on function public.check_or_register_device(text, text) to authenticated;
grant execute on function public.approve_device_request(uuid, uuid) to authenticated;
