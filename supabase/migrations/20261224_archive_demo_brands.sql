-- 封存區：把不再使用的示範／測試品牌整批搬出，不刪資料，可整批還原（2026-12-24）
-- 還原：select bom_private.archive_restore('2026-12-24-demo');
create table if not exists bom_private.archive_items (
  id bigint generated always as identity primary key,
  batch text not null,
  table_name text not null,
  data jsonb not null,
  archived_at timestamptz not null default now(),
  restored_at timestamptz
);
alter table bom_private.archive_items enable row level security;
revoke all on bom_private.archive_items from public, anon, authenticated;
comment on table bom_private.archive_items is '封存區：移出的示範／測試品牌資料，依 id 順序還原（先父表後子表）';

create or replace function bom_private.archive_restore(p_batch text) returns integer
language plpgsql security definer set search_path to '' as $f$
declare r record; n integer := 0;
begin
  for r in select id, table_name, data from bom_private.archive_items
           where batch = p_batch and restored_at is null order by id loop
    execute format('insert into public.%I overriding system value select * from jsonb_populate_record(null::public.%I, $1)', r.table_name, r.table_name) using r.data;
    n := n + 1;
  end loop;
  update bom_private.archive_items set restored_at = now() where batch = p_batch and restored_at is null;
  return n;
end $f$;
revoke all on function bom_private.archive_restore(text) from public, anon, authenticated;
