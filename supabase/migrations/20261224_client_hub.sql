-- 客戶與帳號（portal/clients/）：一次建好客戶、一張卡同步更新 BOM 與損益中心、品牌封存與還原（2026-12-24）
-- 全部只限管理員；多個資料表在同一個交易裡完成，任何一步失敗就整批不生效。

create table if not exists public.client_invites (
  email text primary key check (email = lower(btrim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and char_length(email) <= 200),
  display_name text not null default '' check (char_length(display_name) <= 60),
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
comment on table public.client_invites is '客戶與帳號：對方還沒註冊時先預留的設定；註冊後由管理員按「照預留設定開通」套用';
alter table public.client_invites enable row level security;
drop policy if exists client_invites_admin on public.client_invites;
create policy client_invites_admin on public.client_invites for all to authenticated using ((select bom_private.is_admin())) with check ((select bom_private.is_admin()));
revoke all on public.client_invites from anon;

-- 套用一個帳號的全部設定。p：{status,bom,pl,hr,plan,access,expires_on,note,brands:[id],scopes:[{client,brand,store}],mail}
create or replace function bom_private.account_apply(uid uuid, p jsonb) returns void
language plpgsql security definer set search_path to '' as $f$
declare em text; nm text; st text := p->>'status'; b_old text; l_old text; b_new text; l_new text;
  want_bom boolean := coalesce((p->>'bom')::boolean, false); want_pl boolean := coalesce((p->>'pl')::boolean, false);
  ml boolean := coalesce((p->>'mail')::boolean, false); ex date := nullif(p->>'expires_on','')::date;
  nt text := left(coalesce(p->>'note',''),500); pn text := coalesce(p->>'plan','basic'); ac text := coalesce(p->>'access','edit'); bom_mail boolean;
begin
  if st is null or st not in ('pending','active','suspended','rejected') then raise exception 'CLIENT_BAD_STATUS'; end if;
  select u.email, left(coalesce(u.raw_user_meta_data->>'display_name',''),60) into em, nm from auth.users u where u.id = uid;
  if em is null then raise exception 'CLIENT_NO_USER'; end if;
  if exists (select 1 from public.bom_profiles where user_id = uid and role = 'admin')
     or exists (select 1 from public.pl_profiles where user_id = uid and role = 'admin') then raise exception 'CLIENT_ADMIN_LOCKED'; end if;

  perform set_config('sub.quiet','on',true);
  insert into public.bom_profiles (user_id,email,display_name,role,status,plan) values (uid,em,nm,'client','pending','basic') on conflict (user_id) do nothing;
  if want_pl then insert into public.pl_profiles (user_id,email,display_name) values (uid,em,nm) on conflict (user_id) do nothing; end if;
  select status into b_old from public.bom_profiles where user_id = uid;
  select status into l_old from public.pl_profiles where user_id = uid;
  -- 系統沒勾選：原本使用中就停用，其餘維持原狀
  b_new := case when st <> 'active' then st when want_bom then 'active' when b_old = 'active' then 'suspended' else b_old end;
  l_new := case when st <> 'active' then st when want_pl then 'active' when l_old = 'active' then 'suspended' else l_old end;
  bom_mail := ml and b_new is distinct from b_old and b_new in ('active','suspended') and not (b_new = 'suspended' and st = 'active');

  -- 品牌與損益範圍先寫好，再開通
  delete from public.bom_brand_access a where a.user_id = uid and not (coalesce(p->'brands','[]'::jsonb) ? a.brand_id);
  insert into public.bom_brand_access (user_id, brand_id) select uid, x from jsonb_array_elements_text(coalesce(p->'brands','[]'::jsonb)) x on conflict do nothing;
  if exists (select 1 from public.pl_profiles where user_id = uid) then
    delete from public.pl_access a where a.user_id = uid and not exists (select 1 from jsonb_array_elements(coalesce(p->'scopes','[]'::jsonb)) s
      where s->>'client' = a.client_name and s->>'brand' = a.brand_name and nullif(s->>'store','') is not distinct from a.store_name);
    insert into public.pl_access (user_id, client_name, brand_name, store_name)
      select uid, s->>'client', s->>'brand', nullif(s->>'store','') from jsonb_array_elements(coalesce(p->'scopes','[]'::jsonb)) s on conflict do nothing;
  end if;

  -- 兩邊都要通知時只寄一封（BOM 那封），避免客戶收到兩封幾乎一樣的信
  perform set_config('sub.quiet', case when ml and not bom_mail then 'off' else 'on' end, true);
  update public.pl_profiles set status = l_new, access = ac, expires_on = ex, note = nt where user_id = uid;
  perform set_config('sub.quiet', case when bom_mail then 'off' else 'on' end, true);
  update public.bom_profiles set status = b_new, plan = pn, access = ac, expires_on = ex, note = nullif(nt,'') where user_id = uid;
  perform set_config('sub.quiet','off',true);

  if coalesce((p->>'hr')::boolean,false) then
    insert into public.sub_module_grants (user_id,module,until,note) values (uid,'hr',null,'顧問加開') on conflict (user_id,module) do nothing;
  else delete from public.sub_module_grants where user_id = uid and module = 'hr'; end if;
end $f$;
revoke all on function bom_private.account_apply(uuid,jsonb) from public, anon, authenticated;

create or replace function public.admin_account_save(p_user uuid, p jsonb) returns void
language plpgsql security definer set search_path to '' as $f$
begin
  if not bom_private.is_admin() then raise exception 'CLIENT_ADMIN_ONLY'; end if;
  perform bom_private.account_apply(p_user, p);
  delete from public.client_invites i using auth.users u where u.id = p_user and i.email = lower(u.email) and p->>'status' <> 'pending';
end $f$;

-- 一次建好客戶。p：{company,brand_name,email,contact,phone,stores,make_brand,brand_id,copy_from,brand_data,pl,coach,account:{...},activate}
create or replace function public.admin_client_create(p jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $f$
declare co text := left(btrim(coalesce(p->>'company','')),60); br text := left(btrim(coalesce(p->>'brand_name','')),60);
  em text := lower(btrim(coalesce(p->>'email',''))); bid text := nullif(p->>'brand_id',''); uid uuid; cid bigint; acc jsonb := coalesce(p->'account','{}'::jsonb);
  d jsonb; want_pl boolean := coalesce((p->>'pl')::boolean,false); act boolean := coalesce((p->>'activate')::boolean,false); how text := 'none';
begin
  if not bom_private.is_admin() then raise exception 'CLIENT_ADMIN_ONLY'; end if;
  if co = '' or br = '' then raise exception 'CLIENT_NEED_NAME'; end if;
  if coalesce((p->>'make_brand')::boolean,false) and bid is null then
    if exists (select 1 from public.bom_brands where btrim(name) = br) then raise exception 'CLIENT_BRAND_EXISTS'; end if;
    if nullif(p->>'copy_from','') is not null then select data into d from public.bom_brands where id = p->>'copy_from'; else d := p->'brand_data'; end if;
    if d is null or jsonb_typeof(d) <> 'object' then raise exception 'CLIENT_NO_SOURCE'; end if;
    bid := 'b' || substr(replace(gen_random_uuid()::text,'-',''),1,12);
    insert into public.bom_brands (id,name,data,edited_on_site) values (bid, br, d || jsonb_build_object('name',br,'sample',false), true);
  elsif bid is not null and not exists (select 1 from public.bom_brands where id = bid) then raise exception 'CLIENT_NO_BRAND'; end if;
  if bid is not null and want_pl then
    insert into public.bom_pl_link (brand_id,client_name,brand_name,store_name) values (bid,co,br,null) on conflict (brand_id) do nothing;
  end if;
  if coalesce((p->>'coach')::boolean,false) then
    insert into public.coach_clients (name,stage,contact_name,phone,email,stores,brand_id,pl_client,pl_brand)
    values (br,'輔導中',nullif(btrim(coalesce(p->>'contact','')),''),nullif(btrim(coalesce(p->>'phone','')),''),nullif(em,''),nullif(p->>'stores','')::int,bid,case when want_pl then co end,case when want_pl then br end)
    returning id into cid;
  end if;
  if em <> '' then
    acc := acc || jsonb_build_object('bom', bid is not null, 'pl', want_pl);
    select id into uid from auth.users where lower(email) = em;
    if uid is null then
      if exists (select 1 from public.client_invites where email = em) then raise exception 'CLIENT_INVITE_EXISTS'; end if;
      insert into public.client_invites (email,display_name,settings) values (em,co,acc || jsonb_build_object(
        'brands', case when bid is null then '[]'::jsonb else jsonb_build_array(bid) end,
        'scopes', case when want_pl then jsonb_build_array(jsonb_build_object('client',co,'brand',br,'store',null)) else '[]'::jsonb end));
      how := 'invited';
    else
      -- 已有帳號：保留他原本的品牌與損益範圍，再加上這一個
      acc := acc || jsonb_build_object(
        'brands', (select coalesce(jsonb_agg(distinct x),'[]'::jsonb) from (select brand_id x from public.bom_brand_access where user_id = uid union select bid where bid is not null) q),
        'scopes', (select coalesce(jsonb_agg(jsonb_build_object('client',c,'brand',b,'store',s)),'[]'::jsonb) from (select client_name c, brand_name b, store_name s from public.pl_access where user_id = uid union select co, br, null where want_pl) q));
      if act then perform bom_private.account_apply(uid, acc || '{"status":"active"}'::jsonb); how := 'activated';
      else
        insert into public.client_invites (email,display_name,settings) values (em,co,acc) on conflict (email) do update set settings = excluded.settings, display_name = excluded.display_name;
        how := 'ready';
      end if;
    end if;
  end if;
  return jsonb_build_object('brand_id',bid,'coach_id',cid,'user_id',uid,'account',how);
end $f$;

create or replace function public.admin_brand_rename(p_id text, p_name text) returns void
language plpgsql security definer set search_path to '' as $f$
declare n text := left(btrim(coalesce(p_name,'')),60);
begin
  if not bom_private.is_admin() then raise exception 'CLIENT_ADMIN_ONLY'; end if;
  if n = '' then raise exception 'CLIENT_NEED_NAME'; end if;
  update public.bom_brands set name = n, data = data || jsonb_build_object('name',n), rev = rev + 1, edited_on_site = true where id = p_id;
  if not found then raise exception 'CLIENT_NO_BRAND'; end if;
end $f$;

-- 封存品牌：整批搬進 bom_private.archive_items，再從畫面移除；@ 開頭的列記住「別的資料原本連到這個品牌」
create or replace function public.admin_brand_archive(p_id text) returns text
language plpgsql security definer set search_path to '' as $f$
declare b text := 'brand-' || p_id || '-' || to_char(clock_timestamp() at time zone 'Asia/Taipei','YYYYMMDDHH24MISS'); t text;
begin
  if not bom_private.is_admin() then raise exception 'CLIENT_ADMIN_ONLY'; end if;
  if exists (select 1 from public.sub_subscriptions where bom_brand_id = p_id) then raise exception 'CLIENT_BRAND_IN_SUB'; end if;
  insert into bom_private.archive_items(batch,table_name,data) select b,'bom_brands',to_jsonb(x) from public.bom_brands x where id = p_id;
  if not found then raise exception 'CLIENT_NO_BRAND'; end if;
  foreach t in array array['bom_brand_access','bom_pl_link','bom_suppliers','bom_receipts','bom_pos','bom_counts','bom_count_lines','bom_waste','bom_sales','qsc_audits'] loop
    execute format('insert into bom_private.archive_items(batch,table_name,data) select $1,%L,to_jsonb(x) from public.%I x where brand_id = $2',t,t) using b,p_id;
  end loop;
  foreach t in array array['coach_clients','sop_manuals'] loop
    execute format('insert into bom_private.archive_items(batch,table_name,data) select $1,%L,jsonb_build_object(''id'',x.id,''brand_id'',x.brand_id) from public.%I x where brand_id = $2','@'||t,t) using b,p_id;
  end loop;
  delete from public.bom_brands where id = p_id;
  return b;
end $f$;

create or replace function bom_private.archive_restore(p_batch text) returns integer
language plpgsql security definer set search_path to '' as $f$
declare r record; n integer := 0; t text; ts text[];
begin
  -- 還原要和封存前一模一樣：先暫停自動改值的觸發程序（例如盤點單新增時一律變成未完成），結束後恢復；外鍵檢查仍然有效
  select coalesce(array_agg(distinct table_name),'{}') into ts from bom_private.archive_items where batch = p_batch and restored_at is null and left(table_name,1) <> '@';
  foreach t in array ts loop execute format('alter table public.%I disable trigger user', t); end loop;
  for r in select id, table_name, data from bom_private.archive_items where batch = p_batch and restored_at is null order by id loop
    if left(r.table_name,1) = '@' then
      execute format('update public.%I set brand_id = $1 where id = $2 and brand_id is null', substr(r.table_name,2)) using r.data->>'brand_id', (r.data->>'id')::bigint;
    else
      execute format('insert into public.%I overriding system value select * from jsonb_populate_record(null::public.%I, $1)', r.table_name, r.table_name) using r.data;
    end if;
    n := n + 1;
  end loop;
  foreach t in array ts loop execute format('alter table public.%I enable trigger user', t); end loop;
  update bom_private.archive_items set restored_at = now() where batch = p_batch and restored_at is null;
  return n;
end $f$;
revoke all on function bom_private.archive_restore(text) from public, anon, authenticated;

create or replace function public.admin_archive_list() returns jsonb
language plpgsql stable security definer set search_path to '' as $f$
begin
  if not bom_private.is_admin() then raise exception 'CLIENT_ADMIN_ONLY'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('batch',batch,'at',at,'rows',n,'names',names) order by at desc) from (
    select batch, min(archived_at) at, count(*) n, jsonb_agg(data->>'name') filter (where table_name = 'bom_brands') names
    from bom_private.archive_items where restored_at is null group by batch) q where names is not null), '[]'::jsonb);
end $f$;

create or replace function public.admin_archive_restore(p_batch text) returns integer
language plpgsql security definer set search_path to '' as $f$
begin
  if not bom_private.is_admin() then raise exception 'CLIENT_ADMIN_ONLY'; end if;
  return bom_private.archive_restore(p_batch);
end $f$;

do $$ declare s text; begin
  foreach s in array array['admin_account_save(uuid,jsonb)','admin_client_create(jsonb)','admin_brand_rename(text,text)','admin_brand_archive(text)','admin_archive_list()','admin_archive_restore(text)'] loop
    execute 'revoke all on function public.'||s||' from public, anon'; execute 'grant execute on function public.'||s||' to authenticated';
  end loop; end $$;
