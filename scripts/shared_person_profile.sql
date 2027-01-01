-- 两个服务共用同一笔迁移。只在首次建列时导入，避免重新填回已清空的资料。
DO $migration$
BEGIN
  SET LOCAL lock_timeout = '3s';
  IF NOT EXISTS (SELECT FROM information_schema.columns
                 WHERE table_schema = current_schema() AND table_name = 'people' AND column_name = 'phones') THEN
    ALTER TABLE people ADD COLUMN phones text[] NOT NULL DEFAULT '{}';
    UPDATE people SET phones = ARRAY[btrim(phone)] WHERE nullif(btrim(phone), '') IS NOT NULL;
    IF EXISTS (SELECT FROM information_schema.columns
               WHERE table_schema = current_schema() AND table_name = 'friends' AND column_name = 'phones') THEN
      UPDATE people p SET phones = f.phones FROM friends f
      WHERE p.id = f.id AND cardinality(f.phones) > 0 AND p.phones IS DISTINCT FROM f.phones
        AND (cardinality(p.phones) = 0 OR p.phones[1] = ANY(f.phones));
      IF EXISTS (SELECT FROM people p JOIN friends f USING(id)
                 WHERE cardinality(f.phones) > 0 AND p.phones IS DISTINCT FROM f.phones) THEN
        RAISE EXCEPTION 'Phone records disagree';
      END IF;
    END IF;
  END IF;
  IF NOT EXISTS (SELECT FROM information_schema.columns
                 WHERE table_schema = current_schema() AND table_name = 'people' AND column_name = 'birthday') THEN
    ALTER TABLE people ADD COLUMN birthday text;
    IF EXISTS (SELECT FROM information_schema.columns
               WHERE table_schema = current_schema() AND table_name = 'contacts' AND column_name = 'birth_year') THEN
      UPDATE people p SET birthday = c.birth_year::text FROM contacts c
      WHERE p.id = c.id AND c.birth_year IS NOT NULL;
    END IF;
    IF EXISTS (SELECT FROM information_schema.columns
               WHERE table_schema = current_schema() AND table_name = 'friends' AND column_name = 'birthday') THEN
      IF EXISTS (SELECT FROM people p JOIN friends f USING(id)
                 WHERE p.birthday IS NOT NULL AND f.birthday IS NOT NULL
                   AND left(f.birthday, 4) <> p.birthday) THEN
        RAISE EXCEPTION 'Birth records disagree';
      END IF;
      UPDATE people p SET birthday = f.birthday FROM friends f WHERE f.id = p.id AND f.birthday IS NOT NULL;
    END IF;
  END IF;
END
$migration$;
