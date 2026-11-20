// 建个人履历表 resume（教育/工作时间线条目，小程序内编辑）
// 用法：node scripts/create_resume_table.mjs [--apply]（不带 --apply 只预览 SQL）
import { neon } from "@neondatabase/serverless";
import { readFileSync } from "node:fs";

const APPLY = process.argv.includes("--apply");
const envText = readFileSync("D:/GitHub/MyFood/.env", "utf-8");
const DATABASE_URL = envText.match(/^DATABASE_URL=(.*)$/m)[1].trim().replace(/^["']|["']$/g, "");

async function run(fn) {
  let lastErr;
  for (let i = 0; i < 4; i++) {
    try {
      return await fn();
    } catch (e) {
      lastErr = e;
      await new Promise((r) => setTimeout(r, 800 * (i + 1)));
    }
  }
  throw lastErr;
}

const DDL = `
CREATE TABLE IF NOT EXISTS resume (
  id SERIAL PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('edu','work')),
  period TEXT NOT NULL,
  title TEXT NOT NULL,
  subtitle TEXT NOT NULL DEFAULT '',
  detail TEXT NOT NULL DEFAULT '',
  sort_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
)`;

console.log(`-- 预览 (apply=${APPLY}) --${DDL}`);
if (APPLY) {
  const sql = neon(DATABASE_URL);
  await run(() => sql.query(DDL));
  const cnt = await run(() => sql.query(`SELECT COUNT(*)::int AS n FROM resume`));
  console.log(`resume 表已就绪，当前 ${cnt[0].n} 条`);
} else {
  console.log("dry-run 完成，加 --apply 执行建表");
}
