import { neon } from "@neondatabase/serverless";
import { blog } from "./blog.js";
import { friends } from "./friends.js";
import { resume } from "./resume.js";
import { error, notFound } from "./http.js";
import { authenticate } from "./auth.js";

export async function handle(request, env, connect = neon) {
  const { pathname } = new URL(request.url);
  const { method } = request;
  if (pathname === "/blog" || pathname.startsWith("/blog/")) return blog(request, env.ASSETS);
  if (pathname === "/" || pathname === "/index.html") return new Response("friends-app API");
  const match = pathname.match(/^\/api\/(friends|resume)(?:\/(\d+))?$/);
  if (!match && !pathname.startsWith("/auth/")) return notFound();
  const response = await authenticate(request, env, pathname);
  if (response) return response;
  if (!match) return notFound();
  const id = match[2] === undefined ? null : Number(match[2]);
  if (id !== null && (!Number.isSafeInteger(id) || id < 1)) return error("无效的编号");
  if (!env.DATABASE_URL) return error("服务未配置", 500);

  try {
    const sql = connect(env.DATABASE_URL);
    if (match[1] === "friends") return await friends(sql, request, id, env.FRIEND_PLACE_CITIES);
    return await resume(sql, request, id);
  } catch (err) {
    console.error("Database request failed", method, match[1], err.code);
    return error("服务暂时不可用，请稍后重试", 500);
  }
}

export default { fetch: (request, env) => handle(request, env) };
