-- 仅首次创建数组时导入原号码，重新执行时不能恢复用户已经清空的号码。
DO $migration$
BEGIN
  ALTER TABLE friends ADD COLUMN IF NOT EXISTS birthday text;
  IF NOT EXISTS (SELECT FROM information_schema.columns
                 WHERE table_schema = current_schema() AND table_name = 'friends' AND column_name = 'phones') THEN
    IF EXISTS (SELECT FROM information_schema.columns
               WHERE table_schema = current_schema() AND table_name = 'friends' AND column_name = 'extra_phones') THEN
      ALTER TABLE friends RENAME COLUMN extra_phones TO phones;
    ELSE
      ALTER TABLE friends ADD COLUMN phones text[] NOT NULL DEFAULT '{}';
    END IF;
    UPDATE friends f SET phones = array_prepend(btrim(p.phone), f.phones)
    FROM people p WHERE f.id = p.id AND nullif(btrim(p.phone), '') IS NOT NULL;
  END IF;
END
$migration$;
