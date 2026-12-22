import { error, json, notFound } from "./http.js";

const ORIGIN = "https://tokeiyo929.github.io/blog/";
const TTL = 10 * 60 * 1000;
const cache = new Map();

export async function blog(path, method) {
  if (method !== "GET") return notFound();
  const match = path.match(/^\/blog\/api\/post\/(\d+)$/);
  if (!match && path !== "/blog/api/posts") return notFound();
  const id = match && Number(match[1]);
  if (match && (!Number.isSafeInteger(id) || id <= 0)) return notFound();
  const file = match ? `post${id}.md` : "posts-config.json";
  const hit = cache.get(file);
  if (hit && Date.now() < hit.expires) return json(hit.data);

  try {
    const res = await fetch(ORIGIN + file, { signal: AbortSignal.timeout(12000) });
    if (res.status === 404) return error("文档不存在", 404);
    if (!res.ok) return error("博客源站暂时不可用", 502);
    let data;
    if (match) {
      const raw = await res.text();
      const markdown = raw.replace(/^---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)/, "").trim();
      if (!markdown) return error("文章内容为空", 502);
      data = { id, markdown };
    } else {
      const { posts } = await res.json();
      if (!Array.isArray(posts)) return error("文章目录格式错误", 502);
      data = { posts: posts.map(({ id, title, excerpt, date, category, project }) =>
        ({ id, title, excerpt, date, category, project })) };
    }
    cache.delete(file);
    if (cache.size >= 64) cache.delete(cache.keys().next().value);
    cache.set(file, { expires: Date.now() + TTL, data });
    return json(data);
  } catch {
    return error("文档加载失败，请稍后重试", 502);
  }
}
