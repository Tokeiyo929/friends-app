// 个人履历表 resume（教育/工作时间线，iOS 端编辑）
// 字段遵循 JSON Resume 惯例：start_date/end_date 支持 YYYY / YYYY-MM / YYYY-MM-DD，end 留空=至今
// 用法：node scripts/create_resume_table.mjs [--apply]（不带 --apply 只预览）
// 兼容旧结构：若存在 period/sort_order 旧列则原地迁移，不丢数据
import { neon } from "@neondatabase/serverless";
const APPLY = process.argv.includes("--apply");
const { DATABASE_URL } = process.env;
if (!DATABASE_URL) throw new Error("请设置 DATABASE_URL");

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

// 在同一个事务内完成旧表迁移。
const MIGRATE = [
  `ALTER TABLE resume ADD COLUMN IF NOT EXISTS start_date TEXT`,
  `ALTER TABLE resume ADD COLUMN IF NOT EXISTS end_date TEXT`,
  `UPDATE resume SET start_date = period, end_date = NULL WHERE start_date IS NULL`,
  `ALTER TABLE resume ALTER COLUMN start_date SET NOT NULL`,
  `ALTER TABLE resume DROP COLUMN IF EXISTS period`,
  `ALTER TABLE resume DROP COLUMN IF EXISTS sort_order`,
];

const sql = neon(DATABASE_URL);
const cols = await sql.query(
  `SELECT column_name FROM information_schema.columns
   WHERE table_schema = current_schema() AND table_name = 'resume'`);
const isLegacy = cols.length > 0 && cols.some((c) => c.column_name === "period");

if (isLegacy) {
  console.log(`-- 检测到旧结构（period/sort_order），原地迁移 (apply=${APPLY}) --\n${MIGRATE.join(";\n")}`);
  if (APPLY) {
    await sql.transaction(MIGRATE.map((stmt) => sql.query(stmt)));
    console.log("迁移完成");
  }
} else {
  console.log(`-- ${cols.length ? "结构已是新版" : "表不存在，新建"} (apply=${APPLY}) --${DDL}`);
  if (APPLY && !cols.length) {
    await sql.query(DDL);
    console.log("resume 表已就绪");
  }
}
