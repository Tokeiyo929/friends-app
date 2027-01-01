-- 主号码继续使用共享的 people.phone。生日可以只记录月日。
ALTER TABLE friends
  ADD COLUMN IF NOT EXISTS birthday text,
  ADD COLUMN IF NOT EXISTS extra_phones text[] NOT NULL DEFAULT '{}';
