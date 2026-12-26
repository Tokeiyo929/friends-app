import { test } from "node:test";
import assert from "node:assert/strict";
import { handle } from "../src/worker.js";

const phone = "+8613000000000";
const token = "c".repeat(64);
const auth = { Authorization: "Bearer " + token };

function service(handler) {
  return {
    OWNER_LOGIN: {
      idFromName: name => name,
      get: name => {
        assert.equal(name, "friends-app:owner:v1");
        return { fetch: (input, init) => handler(new Request(input, init)) };
      },
    },
    DATABASE_URL: "test",
  };
}

async function call(env, path, method, headers = {}, body) {
  const request = new Request("https://friends.invalid" + path, {
    method, headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(body),
  });
  return handle(request, env, () => ({ query: async () => [] }));
}

test("仅授权短信登录、会话校验和退出，用户数据不转发给认证服务", async () => {
  let session = false;
  const env = service(async request => {
    const path = new URL(request.url).pathname;
    if (path === "/auth/send") {
      assert.deepEqual(await request.json(), { phone });
      return Response.json({ ok: true });
    }
    if (path === "/auth/verify") {
      const { code } = await request.json();
      if (code !== "012345") return Response.json({ ok: false }, { status: 401 });
      session = true;
      return Response.json({ ok: true, token });
    }
    assert.equal(request.headers.get("Authorization"), auth.Authorization);
    assert.equal(request.headers.get("X-Pin"), null);
    assert.equal(request.body, null);
    if (!session) return Response.json({ ok: false }, { status: 401 });
    if (path === "/auth/logout") {
      assert.equal(request.method, "POST");
      session = false;
    } else {
      assert.equal(request.url, "https://owner/session");
      assert.equal(request.method, "GET");
    }
    return Response.json({ ok: true });
  });

  assert.equal((await call(env, "/auth/send", "POST", {}, { phone })).status, 200);
  const verify = code => call(env, "/auth/verify", "POST", {}, { phone, code });
  assert.equal((await verify("111111")).status, 401);
  assert.equal((await call(env, "/api/friends", "GET", auth)).status, 401);
  assert.deepEqual(await (await verify("012345")).json(), { ok: true, token });
  assert.equal((await call(env, "/api/friends", "GET", auth)).status, 200);
  assert.equal((await call(env, "/api/resume", "GET", auth)).status, 200);
  assert.equal((await call(env, "/api/resume/1?x=test", "PUT", auth, { title: "private" })).status, 400);
  assert.equal((await call(env, "/auth/logout", "POST", auth)).status, 200);
  assert.equal(session, false);
  assert.equal((await call(env, "/api/resume", "GET", auth)).status, 401);
});

test("短信限流原样返回，认证服务异常或未配置时拒绝访问", async () => {
  const limited = service(() => Response.json({ ok: false, retryAfter: 42 }, { status: 429 }));
  const res = await call(limited, "/auth/send", "POST", {}, { phone });
  assert.equal(res.status, 429);
  assert.equal((await res.json()).retryAfter, 42);
  for (const env of [{}, service(() => { throw Error("unavailable"); }),
                     service(() => Response.json({ ok: false })), service(() => new Response("bad"))]) {
    assert.equal((await call(env, "/api/resume", "GET", auth)).status, 503);
  }
});

test("拒绝旧密码、无会话和未开放的认证路径，公开博客不调用登录服务", async () => {
  let calls = 0;
  const env = service(() => { calls++; return Response.json({ ok: true }); });
  env.CONTACTS_PIN = "old";
  const legacy = { "X-Pin": "old" };
  for (const path of ["/api/friends", "/api/resume/1"]) {
    for (const headers of [legacy, {}, { Authorization: "Bearer invalid" }]) {
      assert.equal((await call(env, path, "DELETE", headers)).status, 401);
    }
  }
  assert.equal((await call(env, "/api/login", "POST", legacy, { pin: "old" })).status, 404);
  assert.equal((await call(env, "/auth/session", "POST", auth)).status, 404);
  assert.equal((await call(env, "/auth/send", "GET")).status, 404);
  assert.equal((await call(env, "/auth/logout", "POST")).status, 401);
  assert.equal((await call(env, "/blog", "GET")).status, 308);
  assert.equal(calls, 0);
});
