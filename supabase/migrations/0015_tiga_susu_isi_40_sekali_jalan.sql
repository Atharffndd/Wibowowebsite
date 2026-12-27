-- 0015: tiga susu yang hanya punya satuan dus dijadikan dasar pcs, 1 dus = 40 pcs (sekali jalan, 27 Des 2026). Isi 40 dari pemilik.
-- Jumlah, satuan, harga, total & HPP di nota/barang masuk tidak berubah; hanya isi (faktor) dan mutasi stok yang dihitung dalam pcs.
-- Harga jual pcs sengaja 0 (diisi pemilik). Cadangan: schema bak_dus (tidak terbuka lewat API).
lock table products, product_units, sale_items, purchase_items, return_items, stock_movements in share row exclusive mode;
create schema bak_dus;
revoke all on schema bak_dus from public, anon, authenticated;
create table bak_dus.products as select * from products where active and base_unit = 'dus'
  and name in ('Susu Cimory Full Cream 125ml', 'Susu Clevo Full Cream 125ml', 'Susu Sekolah Full Cream 125ml');
create table bak_dus.product_units as select * from product_units where product_id in (select id from bak_dus.products);
create table bak_dus.sale_items as select * from sale_items where product_id in (select id from bak_dus.products);
create table bak_dus.purchase_items as select * from purchase_items where product_id in (select id from bak_dus.products);
create table bak_dus.stock_movements as select * from stock_movements where product_id in (select id from bak_dus.products);
do $$ begin
  if (select count(*) from bak_dus.products) <> 3 then raise exception 'Barang bukan 3'; end if;
  if exists (select 1 from bak_dus.sale_items where unit <> 'dus' or factor <> 1) or exists (select 1 from bak_dus.purchase_items where unit <> 'dus' or factor <> 1)
    or exists (select 1 from bak_dus.product_units where unit <> 'dus') or exists (select 1 from return_items where product_id in (select id from bak_dus.products)) then raise exception 'Ada satuan lain / retur'; end if;
end $$;
update sale_items set factor = 40, cost_per_base = round(cost_per_base / 40, 4) where product_id in (select id from bak_dus.products);
update purchase_items set factor = 40 where product_id in (select id from bak_dus.products);
update stock_movements set qty_base = qty_base * 40, unit_cost = round(unit_cost / 40, 4), unit_price = round(unit_price / 40, 4) where product_id in (select id from bak_dus.products);
update product_units set factor = 40 where product_id in (select id from bak_dus.products);
insert into product_units (product_id, unit, factor, price_retail, price_wholesale) select id, 'pcs', 1, 0, 0 from bak_dus.products;
update products set base_unit = 'pcs', updated_at = now() where id in (select id from bak_dus.products);
select recompute_avg_cost(id) from bak_dus.products;
do $$ begin
  if exists (select 1 from sale_items s join bak_dus.sale_items o using (id) where s.factor * s.cost_per_base <> o.factor * o.cost_per_base or (s.qty, s.unit, s.price) is distinct from (o.qty, o.unit, o.price))
    or exists (select 1 from stock_movements s join bak_dus.stock_movements o using (id) where s.qty_base * coalesce(s.unit_cost, s.unit_price) <> o.qty_base * coalesce(o.unit_cost, o.unit_price))
    or exists (select 1 from products s join bak_dus.products o using (id) where s.avg_cost * 40 <> o.avg_cost) then raise exception 'Nilai berubah'; end if;
end $$;
