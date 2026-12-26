import { neon } from "@neondatabase/serverless";
import { blog } from "./blog.js";
import { friends } from "./friends.js";
import { resume } from "./resume.js";
import { error, json, notFound, readBody } from "./http.js";

export async function handle(request, env, connect = neon) {
  const { pathname } = new URL(request.url);
  const { method } = request;
  if (pathname === "/blog" || pathname.startsWith("/blog/")) return blog(request, env.ASSETS);
  if (pathname === "/" || pathname === "/index.html") return new Response("friends-app API");
  if (!pathname.startsWith("/api/")) return notFound();

  if (typeof env.CONTACTS_PIN !== "string" || !env.CONTACTS_PIN) return error("服务未配置", 500);
  if (pathname === "/api/login" && method === "POST") {
    const body = await readBody(request);
    return body?.pin === env.CONTACTS_PIN ? json({ ok: true }) : error("PIN 错误", 401);
  }
  if (request.headers.get("X-Pin") !== env.CONTACTS_PIN) return error("未登录", 401);

  const match = pathname.match(/^\/api\/(friends|resume)(?:\/(\d+))?$/);
  if (!match) return notFound();
  const id = match[2] === undefined ? null : Number(match[2]);
  if (id !== null && (!Number.isSafeInteger(id) || id < 1)) return error("无效的编号");
  if (!env.DATABASE_URL) return error("服务未配置", 500);

  try {
    const route = match[1] === "friends" ? friends : resume;
    return await route(connect(env.DATABASE_URL), request, id);
  } catch (err) {
    console.error("Database request failed", method, match[1], err.code);
    return error("服务暂时不可用，请稍后重试", 500);
  }
}

export default { fetch: (request, env) => handle(request, env) };
