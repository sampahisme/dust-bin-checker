-- ================================================================
-- 03_storage.sql
-- Supabase Storage Bucket & Policies untuk Foto Aset & Pengangkutan
-- ================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
    'bin-photos',
    'bin-photos',
    true,
    1048576, -- batas aman 1 MB (target kompresi aplikasi ~150 KB/foto)
    array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- Policy: User terautentikasi boleh melihat foto
drop policy if exists "bin_photos_select_auth" on storage.objects;
create policy "bin_photos_select_auth"
    on storage.objects for select
    to authenticated
    using (bucket_id = 'bin-photos');

-- Policy: User terautentikasi boleh mengunggah foto ke folder pickups/ atau assets/
drop policy if exists "bin_photos_insert_auth" on storage.objects;
create policy "bin_photos_insert_auth"
    on storage.objects for insert
    to authenticated
    with check (bucket_id = 'bin-photos');

-- Policy: Hanya admin yang boleh menghapus foto
drop policy if exists "bin_photos_delete_admin" on storage.objects;
create policy "bin_photos_delete_admin"
    on storage.objects for delete
    to authenticated
    using (bucket_id = 'bin-photos' and public.is_admin());
