-- ================================================================
-- 04_seed.sql
-- Data Awal (8 Kelompok/Armada & 100 Pre-Generated QR Code)
-- ================================================================

-- 1. Seed 8 Kelompok / Armada
insert into public.groups (group_name, vehicle_plate, route_area, driver_only)
values
    ('Kelompok 1', 'B 9001 TO', 'Rute Sektor 1', false),
    ('Kelompok 2', 'B 9002 TO', 'Rute Sektor 2', false),
    ('Kelompok 3', 'B 9003 TO', 'Rute Sektor 3', false),
    ('Kelompok 4', 'B 9004 TO', 'Rute Sektor 4', false),
    ('Kelompok 5', 'B 9005 TO', 'Rute Sektor 5', true),
    ('Kelompok 6', 'B 9006 TO', 'Rute Sektor 6', true),
    ('Kelompok 7', 'B 9007 TO', 'Rute Sektor 7', false),
    ('Kelompok 8', 'B 9008 TO', 'Rute Sektor 8', false)
on conflict (group_name) do nothing;

-- 2. Seed 100 Pre-Generated QR Code (BIN-001 s/d BIN-100) berstatus 'unregistered'
insert into public.bins (qr_code, status)
select 'BIN-' || lpad(gs::text, 3, '0'), 'unregistered'
from generate_series(1, 100) as gs
on conflict (qr_code) do nothing;
