// 个人履历表 resume（教育/工作时间线，小程序内编辑）
// 字段遵循 JSON Resume 惯例：start_date/end_date 支持 YYYY / YYYY-MM / YYYY-MM-DD，end 留空=至今
// 用法：node scripts/create_resume_table.mjs [--apply]（不带 --apply 只预览）
// 兼容旧结构：若存在 period/sort_order 旧列则原地迁移，不丢数据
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
  start_date TEXT NOT NULL,
  end_date TEXT,
  title TEXT NOT NULL,
  subtitle TEXT NOT NULL DEFAULT '',
  detail TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
)`;

// Neon 驱动一次只能执行一条语句，迁移拆分逐条跑
const MIGRATE = [
  `ALTER TABLE resume ADD COLUMN IF NOT EXISTS start_date TEXT`,
  `ALTER TABLE resume ADD COLUMN IF NOT EXISTS end_date TEXT`,
  `UPDATE resume SET start_date = period, end_date = NULL WHERE start_date IS NULL`,
  `ALTER TABLE resume ALTER COLUMN start_date SET NOT NULL`,
  `ALTER TABLE resume DROP COLUMN IF EXISTS period`,
  `ALTER TABLE resume DROP COLUMN IF EXISTS sort_order`,
];

const sql = neon(DATABASE_URL);
const cols = await run(() => sql.query(
  `SELECT column_name FROM information_schema.columns WHERE table_name = 'resume'`));
const isLegacy = cols.length > 0 && cols.some((c) => c.column_name === "period");

if (isLegacy) {
  console.log(`-- 检测到旧结构（period/sort_order），原地迁移 (apply=${APPLY}) --\n${MIGRATE.join(";\n")}`);
  if (APPLY) {
    for (const stmt of MIGRATE) {
      await run(() => sql.query(stmt));
    }
    console.log("迁移完成");
  }
} else {
  console.log(`-- ${cols.length ? "结构已是新版" : "表不存在，新建"} (apply=${APPLY}) --${DDL}`);
  if (APPLY && !cols.length) {
    await run(() => sql.query(DDL));
    console.log("resume 表已就绪");
  }
}

if (APPLY) {
  const cnt = await run(() => sql.query(`SELECT COUNT(*)::int AS n FROM resume`));
  const sample = await run(() => sql.query(
    `SELECT id, kind, start_date, end_date, title FROM resume ORDER BY id`));
  console.log(`resume 共 ${cnt[0].n} 条:`, JSON.stringify(sample));
}
