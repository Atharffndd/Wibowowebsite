-- 0011: standarisasi data (sekali jalan, 26 Des 2026). Disetujui pemilik.
-- Susu yang tercatat 2-3 kali (versi dus & versi pcs) dijadikan satu barang, dasar pcs dengan isi per dus. Nama baku: Jenis + Merek + Varian + Ukuran.
-- Nama, satuan, harga, total & HPP nota lama tidak berubah. Tidak ada yang dihapus. Cadangan: schema bak_standar (tidak terbuka lewat API).
create schema bak_standar;
revoke all on schema bak_standar from public, anon, authenticated;
lock table products, product_units, categories, customers, sales, sale_items, purchases, purchase_items, return_items, stock_movements in share row exclusive mode;
create table bak_standar.products as select * from products;
create table bak_standar.product_units as select * from product_units;
create table bak_standar.categories as select * from categories;
create table bak_standar.customers as select * from customers;
create table bak_standar.sales as select * from sales;
create table bak_standar.sale_items as select * from sale_items;
create table bak_standar.purchases as select * from purchases;
create table bak_standar.purchase_items as select * from purchase_items;
create table bak_standar.return_items as select * from return_items;
create table bak_standar.stock_movements as select * from stock_movements;

-- versi dus -> barang utama (pcs), isi per dus
create table bak_standar.gabung (dari text, ke text, isi numeric);
insert into bak_standar.gabung values
  ('Susu Ultra 125 ML Fullcream', 'Susu Ultra 125 ml fc', 40),
  ('Susu Ultra Milk Reguler 125 Ml', 'Susu Ultra 125 ml fc', 40),
  ('Susu Ultra Mimi 125 ML FC', 'Susu Ultra Mimi 125 ml', 40),
  ('Susu Indomilk 115 ML FC', 'Susu Indomilk 115 ml fc', 40),
  ('Susu Frisian Flag 110 ML FC', 'Susu Frisian Flag 110 Ml FC', 36),
  ('Susu Diamond 125 ML', 'Diamond 125 Ml Fc', 40),
  ('Susu Ultra 200 ML', 'Susu Ultra Milk 200 Ml FC', 24);
create table bak_standar.nama (dari text, jadi text, pcs numeric, dus numeric, isi numeric);
insert into bak_standar.nama values
  ('Susu Ultra 125 ml fc', 'Susu Ultra Full Cream 125ml', 3100, 125000, 40),
  ('Susu Ultra Mimi 125 ml', 'Susu Ultra Mimi Full Cream 125ml', 3125, 122000, 40),
  ('Susu Indomilk 115 ml fc', 'Susu Indomilk Full Cream 115ml', 2750, 112000, 40),
  ('Susu Frisian Flag 110 Ml FC', 'Susu Frisian Flag Full Cream 110ml', 2700, 92000, 36),
  ('Diamond 125 Ml Fc', 'Susu Diamond Full Cream 125ml', 3050, 123000, 40),
  ('Susu Ultra Milk 200 Ml FC', 'Susu Ultra Full Cream 200ml', 4600, 100000, 24),
  ('Diamond 200 Ml Fullcream', 'Susu Diamond Full Cream 200ml', null, null, null),
  ('Susu Cimory 125 ML Fc', 'Susu Cimory Full Cream 125ml', null, null, null),
  ('Susu clevo 125 ml fc', 'Susu Clevo Full Cream 125ml', null, null, null),
  ('Susu Frisian Flag 180 ML FC', 'Susu Frisian Flag Full Cream 180ml', null, null, null),
  ('Susu Sekolah 125 ML FC', 'Susu Sekolah Full Cream 125ml', null, null, null);
create table bak_standar.peta as
select a.id dari, b.id ke, g.isi, g.ke nama from bak_standar.gabung g
join products a on a.active and btrim(a.name) = g.dari join products b on b.active and btrim(b.name) = g.ke;
do $$ begin
  if (select count(*) from bak_standar.peta) <> 7 or exists (select 1 from bak_standar.nama n where (select count(*) from products p where p.active and btrim(p.name) = n.dari) <> 1) then raise exception 'Nama barang tidak cocok'; end if;
  if exists (select 1 from bak_standar.peta m join products p on p.id = m.dari where p.base_unit <> 'dus') or exists (select 1 from bak_standar.peta m join products p on p.id = m.ke where p.base_unit <> 'pcs') then raise exception 'Satuan dasar tidak sesuai'; end if;
  if exists (select 1 from bak_standar.peta m join sale_items i on i.product_id = m.dari where i.active and (lower(i.unit) <> 'dus' or i.factor <> 1))
    or exists (select 1 from bak_standar.peta m join purchase_items i on i.product_id = m.dari where i.active and (lower(i.unit) <> 'dus' or i.factor <> 1)) then raise exception 'Ada baris selain dus'; end if;
end $$;

-- 1. Dus -> pcs, lalu pindah ke barang utama
update stock_movements s set qty_base = s.qty_base * m.isi, unit_cost = s.unit_cost / m.isi, unit_price = s.unit_price / m.isi, product_id = m.ke from bak_standar.peta m where s.product_id = m.dari;
update sale_items i set factor = i.factor * m.isi, cost_per_base = round(i.cost_per_base / m.isi, 4), product_id = m.ke from bak_standar.peta m where i.product_id = m.dari;
update purchase_items i set factor = i.factor * m.isi, product_id = m.ke from bak_standar.peta m where i.product_id = m.dari;
update return_items i set factor = i.factor * m.isi, product_id = m.ke from bak_standar.peta m where i.product_id = m.dari;
insert into product_units (product_id, unit, factor, price_retail, price_wholesale)
select p.id, x.unit, x.isi, x.harga, x.harga from bak_standar.nama n join products p on p.active and btrim(p.name) = n.dari
cross join lateral (values ('pcs', 1::numeric, n.pcs), ('dus', n.isi, n.dus)) x(unit, isi, harga) where n.isi is not null
on conflict (product_id, unit) do update set factor = excluded.factor, price_retail = excluded.price_retail, price_wholesale = excluded.price_wholesale
where (product_units.factor, product_units.price_wholesale) is distinct from (excluded.factor, excluded.price_wholesale);
-- Kakap: satuan kembar "KG" (isi 175, salah) dititipkan ke barang nonaktif, harganya dipakai di "kg"
update product_units u set product_id = (select id from products where not active and btrim(name) = 'Abon Ayam' limit 1) from products p where p.id = u.product_id and p.active and btrim(p.name) = 'Ikan Kakap Fillet' and u.unit = 'KG';
update product_units u set price_retail = 61000, price_wholesale = 61000 from products p where p.id = u.product_id and p.active and btrim(p.name) = 'Ikan Kakap Fillet' and u.unit = 'kg';

-- 2. Barang dobel nonaktif, nama baku, kategori, stok minimal
update products p set min_stock = x.s from (select m.ke, max(a.min_stock * m.isi) s from bak_standar.peta m join products a on a.id = m.dari group by 1) x where p.id = x.ke and x.s > 0;
update products p set active = false, updated_at = now(), notes = concat_ws(' | ', nullif(p.notes, ''), 'Digabung ke "' || n.jadi || '" (26 Des 2026)')
from bak_standar.peta m join bak_standar.nama n on n.dari = m.nama where p.id = m.dari;
update products p set name = n.jadi, updated_at = now() from bak_standar.nama n where p.active and btrim(p.name) = n.dari;
update products set name = 'Ikan Kakap Fillet' where active and btrim(name) = 'Ikan Kakap Fillet';
update products set category_id = (select id from categories where name = 'Susu') where name ilike 'susu %' or category_id = (select id from categories where name = 'susu');
update categories set name = 'Lainnya' where name = 'susu';

-- 3. Stok Ultra 125ml di Gudang 1-P minus 600 dus padahal datangnya ke Gudang 2-R: dicatat sebagai pindah gudang
select save_adjustment(jsonb_build_object('type', 'transfer', 'date', '2026-12-26',
  'warehouse_id', (select id from warehouses where name = 'Gudang 2-R'), 'to_warehouse_id', (select id from warehouses where name = 'Gudang 1-P'),
  'notes', 'Koreksi: 600 dus tercatat keluar dari 1-P padahal masuknya di 2-R',
  'items', jsonb_build_array(jsonb_build_object('product_id', (select id from products where active and name = 'Susu Ultra Full Cream 125ml'), 'qty', 24000))));

-- 4. Barang masuk percobaan ("Coba Barang Atha") dibatalkan
select cancel_document('purchase', b.id) from purchases b where b.status = 'aktif'
  and exists (select 1 from purchase_items i join products p on p.id = i.product_id where i.purchase_id = b.id and i.active and p.name = 'Coba Barang Atha')
  and not exists (select 1 from purchase_items i join products p on p.id = i.product_id where i.purchase_id = b.id and i.active and p.name <> 'Coba Barang Atha');
update stock_movements s set void = true from products p where p.id = s.product_id and p.name = 'Coba Barang Atha' and s.type in ('transfer_in', 'transfer_out') and not s.void;
select recompute_avg_cost(id) from products where active;

-- (Perapian nama & penautan pelanggan sengaja tidak ditulis di sini karena repo ini publik; daftarnya ada di schema cadangan.)

-- 6. Pengaman: satu saja tidak cocok, semuanya dibatalkan
do $$
begin
  if exists (select 1 from sales s full join bak_standar.sales b using (id) where (to_jsonb(s) - '{customer_id,updated_at}'::text[]) is distinct from (to_jsonb(b) - '{customer_id,updated_at}'::text[])) then raise exception 'Isi nota berubah'; end if;
  if exists (select 1 from sale_items s full join bak_standar.sale_items b using (id) where (to_jsonb(s) - '{product_id,factor,cost_per_base}'::text[]) is distinct from (to_jsonb(b) - '{product_id,factor,cost_per_base}'::text[]) or abs(s.factor * s.cost_per_base - b.factor * b.cost_per_base) > 0.01) then raise exception 'Baris nota berubah'; end if;
  if exists (select 1 from purchase_items s full join bak_standar.purchase_items b using (id) where (to_jsonb(s) - '{product_id,factor}'::text[]) is distinct from (to_jsonb(b) - '{product_id,factor}'::text[])) then raise exception 'Baris barang masuk berubah'; end if;
  if exists (select 1 from return_items s full join bak_standar.return_items b using (id) where (to_jsonb(s) - '{product_id,factor}'::text[]) is distinct from (to_jsonb(b) - '{product_id,factor}'::text[])) then raise exception 'Retur berubah'; end if;
  if (select count(*) from purchases s join bak_standar.purchases b using (id) where to_jsonb(s) is distinct from to_jsonb(b)) <> 3 then raise exception 'Barang masuk yang dibatalkan bukan 3'; end if;
  if exists (select 1 from sale_items i join sales n on n.id = i.sale_id where i.active and n.status = 'aktif' and not exists (select 1 from stock_movements s where s.ref_id = i.sale_id and s.product_id = i.product_id and not s.void and s.qty_base = -i.qty * i.factor)) then raise exception 'Mutasi jual tidak cocok'; end if;
  if exists (select 1 from stock_movements where not void group by product_id, warehouse_id having sum(qty_base) < 0) then raise exception 'Masih ada stok minus'; end if;
  if exists (select 1 from products where active group by lower(btrim(name)) having count(*) > 1) or exists (select 1 from customers where active group by lower(btrim(name)) having count(*) > 1) then raise exception 'Masih ada nama kembar'; end if;
  if exists (select 1 from sales where customer_id is null and status = 'aktif') then raise exception 'Masih ada nota tanpa pelanggan'; end if;
end $$;
