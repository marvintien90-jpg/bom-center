-- 顧問工作台：客戶旅程「移到歷史紀錄」（2026-12-02）
-- 卡片可以從客戶旅程收起來，不刪資料；收起來的名單也不再出現在今日要做與每日提醒信。
alter table public.checkup_leads add column if not exists board_hidden_at timestamptz;
alter table public.coach_clients add column if not exists board_hidden_at timestamptz;

-- 待辦：每日提醒信 checkup_private.daily_reminder() 也要加上 board_hidden_at is null（尚未套用，需 Marvin 同意）。
