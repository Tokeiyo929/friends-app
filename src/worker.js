// 朋友展示应用 - Cloudflare Worker（纯 API，网页版已移除，小程序为唯一入口）
// 数据：与 contacts-app 共用 Neon Postgres 的 friends 表（微信导入的非亲人好友）
//       resume 表存站主个人履历（教育/工作），小程序内编辑
import { neon } from "@neondatabase/serverless";

const json = (data, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8" },
  });

const text = (body) =>
  new Response(body, { headers: { "Content-Type": "text/plain; charset=utf-8" } });

// ---------- 博客中转（公开，无需 PIN；源站为 GitHub Pages 上的静态博客） ----------
const BLOG_ORIGIN = "https://tokeiyo929.github.io/blog/";
const BLOG_CACHE_MS = 10 * 60 * 1000;
const blogCache = new Map();

async function blogFetchText(key, path) {
  const hit = blogCache.get(key);
  if (hit && Date.now() - hit.at < BLOG_CACHE_MS) return hit.data;
  const res = await fetch(BLOG_ORIGIN + path);
  if (!res.ok) {
    const err = new Error(res.status === 404 ? "文章不存在" : "博客源站返回 " + res.status);
    err.upstreamStatus = res.status;
    throw err;
  }
  const data = await res.text();
  blogCache.set(key, { at: Date.now(), data });
  return data;
}

// 日期格式沿用 JSON Resume 规范：YYYY / YYYY-MM / YYYY-MM-DD
const DATE_RE = /^([1-2][0-9]{3}-[0-1][0-9]-[0-3][0-9]|[1-2][0-9]{3}-[0-1][0-9]|[1-2][0-9]{3})$/;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (typeof env.DATABASE_URL !== "string" || !env.DATABASE_URL) {
      return json({ error: "DATABASE_URL missing" }, 500);
    }
    if (typeof env.CONTACTS_PIN !== "string" || !env.CONTACTS_PIN) {
      return json({ error: "CONTACTS_PIN missing" }, 500);
    }

    // ---------- 博客（公开接口，放在 PIN 鉴权之前） ----------
    if (url.pathname.startsWith("/blog/")) {
      try {
        if (url.pathname === "/blog/api/posts" && request.method === "GET") {
          const raw = await blogFetchText("config", "posts-config.json");
          const config = JSON.parse(raw);
          const posts = (Array.isArray(config.posts) ? config.posts : []).map((p) => ({
            id: p.id,
            title: p.title,
            excerpt: p.excerpt,
            date: p.date,
            category: p.category,
            project: p.project,
          }));
          return json({ posts });
        }

        const postMatch = url.pathname.match(/^\/blog\/api\/post\/(\d+)$/);
        if (postMatch && request.method === "GET") {
          const raw = await blogFetchText("post" + postMatch[1], `post${postMatch[1]}.md`);
          // 剥掉 YAML front matter（标题/分类等元信息已在列表接口里）
          const markdown = raw.replace(/^---\r?\n[\s\S]*?\r?\n---\r?\n?/, "").trim();
          return json({ id: Number(postMatch[1]), markdown });
        }

        return json({ error: "not found" }, 404);
      } catch (e) {
        return json({ error: String(e.message || e) }, e.upstreamStatus === 404 ? 404 : 502);
      }
    }

    // ---------- 登录 ----------
    if (url.pathname === "/api/login" && request.method === "POST") {
      const { pin } = await request.json().catch(() => ({}));
      if (pin === env.CONTACTS_PIN) return json({ ok: true });
      return json({ error: "PIN 错误" }, 401);
    }

    // ---------- API 鉴权 ----------
    if (url.pathname.startsWith("/api/")) {
      const pin = request.headers.get("X-Pin");
      if (pin !== env.CONTACTS_PIN) return json({ error: "未登录" }, 401);
      const sql = neon(env.DATABASE_URL);

      try {
        if (url.pathname === "/api/friends" && request.method === "GET") {
          const rows = await sql`
            SELECT id, wxid, wechat_id, remark, nickname, phone, country, province, city,
                   prefix, signature, description, avatar_url, tags, notes, starred,
                   added_at, updated_at
            FROM friends ORDER BY id`;
          return json({ friends: rows });
        }

        const idMatch = url.pathname.match(/^\/api\/friends\/(\d+)$/);
        if (idMatch && request.method === "GET") {
          const rows = await sql`SELECT * FROM friends WHERE id = ${Number(idMatch[1])}`;
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ friend: rows[0] });
        }

        if (idMatch && request.method === "PATCH") {
          const b = await request.json();
          const id = Number(idMatch[1]);
          const params = [];
          const sets = [];
          const push = (col, val) => { params.push(val); sets.push(`${col} = $${params.length}`); };
          if (typeof b.remark === "string") push("remark", b.remark);
          if (typeof b.phone === "string") push("phone", b.phone);
          if (typeof b.notes === "string") push("notes", b.notes);
          if (typeof b.starred === "boolean") push("starred", b.starred);
          if (!sets.length) return json({ error: "无可更新字段" }, 400);
          sets.push("updated_at = now()");
          params.push(id);
          const rows = await sql.query(
            `UPDATE friends SET ${sets.join(", ")} WHERE id = $${params.length} RETURNING *`, params);
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ ok: true, friend: rows[0] });
        }

        if (idMatch && request.method === "DELETE") {
          const id = Number(idMatch[1]);
          const rows = await sql`DELETE FROM friends WHERE id = ${id} RETURNING id`;
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ ok: true });
        }

        // ---------- 个人履历 ----------
        if (url.pathname === "/api/resume" && request.method === "GET") {
          const rows = await sql`
            SELECT id, kind, start_date, end_date, title, subtitle, detail
            FROM resume ORDER BY kind, start_date DESC, id DESC`;
          return json({ resume: rows });
        }

        if (url.pathname === "/api/resume" && request.method === "POST") {
          const b = await request.json();
          const kind = b.kind === "work" ? "work" : "edu";
          const start = typeof b.start_date === "string" ? b.start_date.trim() : "";
          const end = typeof b.end_date === "string" ? b.end_date.trim() : "";
          const title = typeof b.title === "string" ? b.title.trim() : "";
          if (!start || !title) return json({ error: "开始时间和名称必填" }, 400);
          if (!DATE_RE.test(start)) return json({ error: "开始时间格式：2021 或 2021-09" }, 400);
          if (end && !DATE_RE.test(end)) return json({ error: "结束时间格式：2021 或 2021-09" }, 400);
          const rows = await sql`
            INSERT INTO resume (kind, start_date, end_date, title, subtitle, detail)
            VALUES (${kind}, ${start}, ${end || null}, ${title},
                    ${typeof b.subtitle === "string" ? b.subtitle.trim() : ""},
                    ${typeof b.detail === "string" ? b.detail.trim() : ""})
            RETURNING *`;
          return json({ ok: true, entry: rows[0] });
        }

        const resumeMatch = url.pathname.match(/^\/api\/resume\/(\d+)$/);
        if (resumeMatch && request.method === "PATCH") {
          const b = await request.json();
          const params = [];
          const sets = [];
          const push = (col, val) => { params.push(val); sets.push(`${col} = $${params.length}`); };
          if (b.kind === "edu" || b.kind === "work") push("kind", b.kind);
          if (typeof b.start_date === "string") {
            const v = b.start_date.trim();
            if (!DATE_RE.test(v)) return json({ error: "开始时间格式：2021 或 2021-09" }, 400);
            push("start_date", v);
          }
          if (typeof b.end_date === "string") {
            const v = b.end_date.trim();
            if (v && !DATE_RE.test(v)) return json({ error: "结束时间格式：2021 或 2021-09" }, 400);
            push("end_date", v || null);
          }
          if (typeof b.title === "string") push("title", b.title.trim());
          if (typeof b.subtitle === "string") push("subtitle", b.subtitle.trim());
          if (typeof b.detail === "string") push("detail", b.detail.trim());
          if (!sets.length) return json({ error: "无可更新字段" }, 400);
          params.push(Number(resumeMatch[1]));
          const rows = await sql.query(
            `UPDATE resume SET ${sets.join(", ")} WHERE id = $${params.length} RETURNING *`, params);
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ ok: true, entry: rows[0] });
        }

        if (resumeMatch && request.method === "DELETE") {
          const id = Number(resumeMatch[1]);
          const rows = await sql`DELETE FROM resume WHERE id = ${id} RETURNING id`;
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ ok: true });
        }

        return json({ error: "not found" }, 404);
      } catch (e) {
        return json({ error: String(e.message || e) }, 500);
      }
    }

    // ---------- 占位（网页版已移除） ----------
    if (url.pathname === "/" || url.pathname === "/index.html") return text("friends-app API");
    return new Response("Not found", { status: 404 });
  },
};
