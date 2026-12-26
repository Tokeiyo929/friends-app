import { error, json, notFound } from "./http.js";

// 固定的独立实例复用知序的机主号码和短信配置，不共享验证码计数或会话。
// 不允许请求方指定实例名或内部校验路径。
const instance = "friends-app:owner:v1";
const unavailable = () => error("登录服务暂不可用，请稍后重试", 503);
const unauthorized = () => error("登录已失效，请重新登录", 401);

// 仅已验证的业务请求返回 null。短信和退出请求在这里直接返回响应。
export async function authenticate(request, env, path) {
  const auth = path.startsWith("/auth/");
  const login = path === "/auth/send" || path === "/auth/verify";
  if (auth && (request.method !== "POST" || (!login && path !== "/auth/logout"))) return notFound();
  const authorization = request.headers.get("Authorization");
  if (!login && !/^Bearer [a-f0-9]{64}$/.test(authorization ?? "")) return unauthorized();

  try {
    const owner = env.OWNER_LOGIN.get(env.OWNER_LOGIN.idFromName(instance));
    if (login) return await owner.fetch(request);
    // 业务请求只传会话头，联系人、履历和请求参数不进入认证服务。
    const result = await owner.fetch(auth ? "https://owner/auth/logout" : "https://owner/session", {
      method: auth ? "POST" : "GET", headers: { Authorization: authorization },
    });
    if (result.status === 401) return unauthorized();
    if (result.status !== 200 || (await result.json())?.ok !== true) return unavailable();
    return auth ? json({ ok: true }) : null;
  } catch {
    return unavailable();
  }
}
