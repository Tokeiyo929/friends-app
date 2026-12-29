-- 只给好友增加可选的当前工作单位，不改动共享人物资料和现有分组。
ALTER TABLE friends ADD COLUMN IF NOT EXISTS workplace text;
