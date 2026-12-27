-- 0014: nota lama (payment_plan kosong) tidak bisa diubah lagi, hanya dibatalkan (pilihan pemilik, 27 Des 2026).
create or replace function public.save_sale_ex(p jsonb)
 returns uuid
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_id uuid := nullif(p->>'id', '')::uuid;
  v_new boolean := v_id is null;
  d sales;
begin
  if exists (select 1 from sales where id = v_id and payment_plan is null) then
    raise exception 'Nota lama tidak bisa diubah. Batalkan nota ini, lalu buat nota baru.';
  end if;
  v_id := save_sale(resolve_new(p, 'sale'));
  if v_new then
    update sales set payment_plan = coalesce(nullif(p->>'payment_plan', ''), nullif(p->>'payment_method', '')) where id = v_id;
  end if;
  select * into d from sales where id = v_id;
  if d.payment_plan is null then
    raise exception 'Pilih metode bayar.';
  end if;
  if d.due_date is null and d.total - d.paid_amount - d.return_amount > 0.5 then
    raise exception 'Nota belum lunas. Isi tanggal jatuh tempo.';
  end if;
  return v_id;
end $function$;
