-- 顧問工具：各清單「移到歷史紀錄」＋客戶品牌（列印報告用）（2026-12-02）
alter table public.org_plans add column if not exists board_hidden_at timestamptz;
alter table public.fr_plans add column if not exists board_hidden_at timestamptz;
alter table public.sop_manuals add column if not exists board_hidden_at timestamptz;
alter table public.coach_clients add column if not exists brand jsonb not null default '{}'::jsonb;
comment on column public.coach_clients.brand is '業主品牌（列印報告用）：{display 顯示名稱, logo 小圖 data URL, color 主色 #hex, slogan 標語}';
