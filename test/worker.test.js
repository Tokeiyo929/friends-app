import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PGlite } from "@electric-sql/pglite";
import { handle } from "../src/worker.js";

const db = new PGlite();
const token = "a".repeat(64);
const env = {
  DATABASE_URL: "in-memory",
  OWNER_LOGIN: {
    idFromName: name => name,
    get: () => ({
      fetch(url, init) {
        assert.equal(url, "https://owner/session");
        const ok = init.headers.Authorization === "Bearer " + token;
        return Response.json({ ok }, { status: ok ? 200 : 401 });
      },
    }),
  },
};
const sql = { query: async (query, params) => (await db.query(query, params)).rows };
const profileMigration = readFileSync(new URL("../scripts/shared_person_profile.sql", import.meta.url), "utf8");

before(async () => {
  await db.exec(`
    CREATE TABLE people (id int PRIMARY KEY, name text CHECK (name <> 'invalid'),
      phone text, province text, city text, description text, avatar_url text, notes text, added_at timestamptz);
    CREATE TABLE friends (id int PRIMARY KEY REFERENCES people, resume text);
    INSERT INTO people (id, name, notes) VALUES (1, 'A', 'note'), (2, 'B', null), (3, null, null);
    UPDATE people SET phone = ' 123 ' WHERE id = 1;
    INSERT INTO friends VALUES (1, 'first'), (3, null);
    CREATE TABLE resume (id serial PRIMARY KEY, kind text NOT NULL, start_date text NOT NULL,
      end_date text, title text NOT NULL, subtitle text NOT NULL, detail text NOT NULL);
  `);
  const workplaceMigration = readFileSync(new URL("../scripts/add_friend_workplace.sql", import.meta.url), "utf8");
  for (const migration of [workplaceMigration, profileMigration]) {
    await db.exec(migration);
    await db.exec(migration);
  }
});
after(() => db.close());

async function call(path, method = "GET", body, session = token) {
  const req = new Request("https://local" + path, {
    method, headers: { Authorization: "Bearer " + session }, body: JSON.stringify(body),
  });
  const res = await handle(req, env, () => sql);
  return { status: res.status, ...await res.json() };
}

test("登录校验、无效请求和私有接口鉴权", async () => {
  assert.equal((await call("/api/login", "POST", { pin: "test" })).status, 404);
  assert.equal((await call("/api/friends", "GET", undefined, "bad")).status, 401);
  assert.equal((await call("/api/resume", "GET", undefined, "b".repeat(64))).status, 401);
  assert.equal((await call("/api/resume", "POST", null)).status, 400);
  assert.equal((await call("/api/friends/0")).status, 400);
});

test("联系人列表精简，详情保留备注，修改仅限好友", async () => {
  const { friends } = await call("/api/friends");
  assert.equal(friends.length, 2);
  assert.deepEqual(Object.keys(friends[0]).sort(),
    ["added_at", "avatar_url", "city", "id", "name", "phones", "resume", "workplace"]);
  assert.deepEqual(friends.find(f => f.id === 1).phones, ["123"]);
  assert.deepEqual(friends.find(f => f.id === 3).phones, []);
  assert.equal(friends.find(f => f.id === 1).resume, "first");
  assert.equal(friends.find(f => f.id === 3).resume, null);
  assert.equal((await call("/api/friends/1")).friend.notes, "note");
  assert.equal((await call("/api/friends/2", "PATCH", { name: "X" })).status, 404);
  assert.equal((await call("/api/friends/2", "PATCH", { resume: "X" })).status, 404);
  assert.equal((await call("/api/friends/1", "PATCH", { name: "O'Brien" })).status, 200);
  assert.equal((await call("/api/friends/1", "PATCH", { phones: ["100"], resume: "new" })).ok, true);
  const { friend } = await call("/api/friends/1");
  assert.equal(friend.name, "O'Brien");
  assert.deepEqual(friend.phones, ["100"]);
  assert.equal("phone" in friend, false);
  assert.equal(friend.resume, "new");
  assert.equal((await call("/api/friends")).friends.find(f => f.id === 1).resume, friend.resume);
});

test("组织城市配置仅随已登录的好友列表返回，独立于个人城市", async () => {
  assert.deepEqual((await call("/api/friends")).place_cities, {});
  env.FRIEND_PLACE_CITIES = JSON.stringify({ " 海滨   学院 ": " 厦门市 ", "空值": null });
  try {
    const list = await call("/api/friends");
    assert.deepEqual(list.place_cities, { "海滨 学院": "厦门" });
    assert.ok(list.friends.every(f => f.city === null));
    assert.equal((await call("/api/friends/1")).place_cities, undefined);
    assert.equal((await call("/api/friends", "GET", undefined, "bad")).place_cities, undefined);
  } finally {
    delete env.FRIEND_PLACE_CITIES;
  }
});

test("单独编辑或清空认识地点只更新当前好友的履历", async () => {
  const path = "/api/friends/1";
  const original = (await call(path)).friend;
  for (const resume of ["海滨大学", "", original.resume]) {
    assert.equal((await call(path, "PATCH", { resume })).ok, true);
    assert.deepEqual((await call(path)).friend, { ...original, resume });
    assert.equal((await call("/api/friends")).friends.find(f => f.id === 1).resume, resume);
  }
  assert.equal((await call(path, "PATCH", { resume: "unauthorized" }, "bad")).status, 401);
  assert.deepEqual((await call(path)).friend, original);
});

test("现工作单位可独立修改或清空，与认识地点互不覆盖", async () => {
  const path = "/api/friends/1";
  const original = (await call(path)).friend;
  assert.equal(original.workplace, null);
  assert.equal((await call(path, "PATCH", { workplace: "单位" }, "bad")).status, 401);
  assert.equal((await call("/api/friends/2", "PATCH", { workplace: "单位" })).status, 404);
  assert.equal((await call(path, "PATCH", { workplace: 42, resume: "不可写入" })).status, 400);
  assert.equal((await call(path, "PATCH", { workplace: "  O'Brien 工作室  " })).ok, true);
  assert.deepEqual((await call(path)).friend, { ...original, workplace: "O'Brien 工作室" });
  assert.equal((await call(path, "PATCH", { resume: "海滨大学" })).ok, true);
  assert.equal((await call("/api/friends")).friends.find(f => f.id === 1).workplace, "O'Brien 工作室");
  assert.equal((await call(path, "PATCH", { workplace: "  ", resume: original.resume })).ok, true);
  assert.deepEqual((await call(path)).friend, original);
});

test("仅编辑和清空城市，不返回或改写共享省份", async () => {
  const path = "/api/friends/1";
  await sql.query("UPDATE people SET province = '江西' WHERE id = 1");
  const original = (await call(path)).friend;
  assert.equal(Object.hasOwn(original, "province"), false);
  assert.equal((await call(path, "PATCH", { city: "错误" }, "bad")).status, 401);
  assert.equal((await call("/api/friends/2", "PATCH", { city: "错误" })).status, 404);
  assert.equal((await sql.query("SELECT city FROM people WHERE id = 2"))[0].city, null);
  assert.equal((await call(path, "PATCH", { province: "错误" })).status, 400);
  for (const invalid of [{ city: null }, { city: [] }, { city: 5 }]) {
    assert.equal((await call(path, "PATCH", { ...invalid, resume: "错误" })).status, 400);
  }
  assert.deepEqual((await call(path)).friend, original);
  const next = { ...original, city: "南昌", workplace: "工作室" };
  assert.equal((await call(path, "PATCH", { city: " 南昌  ", workplace: "工作室" })).ok, true);
  assert.deepEqual((await call(path)).friend, next);
  assert.equal((await call(path, "PATCH", { city: "宜春" })).ok, true);
  const row = (await call("/api/friends")).friends.find(f => f.id === 1);
  assert.equal(row.city, "宜春");
  assert.equal((await call(path, "PATCH", { city: "  " })).ok, true);
  assert.deepEqual((await call(path)).friend, { ...next, city: null });
  assert.equal((await call(path, "PATCH", { workplace: "" })).ok, true);
  assert.deepEqual((await call(path)).friend, original);
  assert.equal((await sql.query("SELECT province FROM people WHERE id = 1"))[0].province, "江西");
});

test("生日支持仅月日和完整日期，拒绝无效日期，省略保留、留空清除", async () => {
  const path = "/api/friends/1";
  const original = (await call(path)).friend;
  assert.equal(original.birthday, null);
  for (const birthday of ["02-29", "2000-02-29", "2001", "12-31"]) {
    assert.equal((await call(path, "PATCH", { birthday })).ok, true);
    assert.deepEqual((await call(path)).friend, { ...original, birthday });
  }
  for (const birthday of ["02-30", "2021-02-29", "2020-04-31", "2999-01-01", "2999", "00-00", "2-1", null, 25]) {
    assert.equal((await call(path, "PATCH", { birthday, city: "错误" })).status, 400);
  }
  assert.equal((await call(path, "PATCH", { workplace: "" })).ok, true);
  assert.deepEqual((await call(path)).friend, { ...original, birthday: "12-31" });
  assert.equal((await call(path, "PATCH", { birthday: "" })).ok, true);
  assert.deepEqual((await call(path)).friend, original);
});

test("多号码与生日可一起保存，支持修改、删除主号码、清空和独立更新", async () => {
  const path = "/api/friends/1";
  const original = (await call(path)).friend;
  const phones = [" 138 0000 0123 ", "+1 (202) 555-0100", "010-12345678"];
  const patch = { phones, birthday: "03-04" };
  assert.equal((await call(path, "PATCH", patch, "bad")).status, 401);
  assert.equal((await call("/api/friends/2", "PATCH", patch)).status, 404);
  assert.equal((await sql.query("SELECT phone FROM people WHERE id=2"))[0].phone, null);
  for (const invalid of [null, "123", [42], [" "], ["12a"], ["123", "1 2-3"]]) {
    assert.equal((await call(path, "PATCH", { ...patch, phones: invalid })).status, 400);
  }
  assert.deepEqual((await call(path)).friend, original);
  assert.equal((await call(path, "PATCH", patch)).ok, true);
  const expected = phones.map(s => s.trim());
  assert.deepEqual((await call(path)).friend, { ...original, phones: expected, birthday: "03-04" });
  const summary = (await call("/api/friends")).friends.find(f => f.id === 1);
  assert.deepEqual(summary.phones, expected);
  assert.deepEqual((await sql.query("SELECT phones FROM people WHERE id=1"))[0].phones, expected);
  assert.equal("birthday" in summary, false);
  assert.equal((await call(path, "PATCH", { phones: [phones[1], "555-0101"] })).ok, true);
  assert.deepEqual((await call(path)).friend, { ...original, phones: [phones[1], "555-0101"], birthday: "03-04" });
  assert.equal((await call(path, "PATCH", { phones: [] })).ok, true);
  await db.exec(profileMigration);
  assert.deepEqual((await call(path)).friend, { ...original, phones: [], birthday: "03-04" });
  assert.equal((await call(path, "PATCH", { phones: original.phones, birthday: "" })).ok, true);
  assert.deepEqual((await call(path)).friend, original);
});

test("已有附加号码时也合并成一个数组，只导入一次", async () => {
  await db.exec(`
    BEGIN;
    CREATE SCHEMA staged;
    SET LOCAL search_path = staged;
    CREATE TABLE people(id int PRIMARY KEY, phone text);
    CREATE TABLE friends(id int PRIMARY KEY, birthday text, phones text[] NOT NULL DEFAULT '{}');
    CREATE TABLE contacts(id int PRIMARY KEY, birth_year smallint);
    INSERT INTO people VALUES (1, '101'), (2, NULL), (3, NULL);
    INSERT INTO friends VALUES (1, '02-29', '{101,102,103}'), (2, NULL, '{201}');
    INSERT INTO contacts VALUES (3, 1980);
  `);
  try {
    await db.exec(profileMigration);
    await db.exec(profileMigration);
    assert.deepEqual(await sql.query("SELECT id, birthday, phones FROM people ORDER BY id"), [
      { id: 1, birthday: "02-29", phones: ["101", "102", "103"] },
      { id: 2, birthday: null, phones: ["201"] },
      { id: 3, birthday: "1980", phones: [] },
    ]);
  } finally {
    await db.exec("ROLLBACK");
  }
});

test("跨表更新失败时回滚，错误响应不暴露数据库内容", async (t) => {
  const log = t.mock.method(console, "error", () => {});
  const original = (await call("/api/friends/1")).friend;
  const result = await call("/api/friends/1", "PATCH", {
    name: "invalid", resume: "lost", workplace: "lost", city: "lost", phones: ["123", "456"], birthday: "01-01"
  });
  assert.equal(result.status, 500);
  assert.equal(log.mock.calls[0].arguments.at(-1), "23514");
  assert.doesNotMatch(result.error, /people|invalid/);
  assert.deepEqual((await call("/api/friends/1")).friend, original);
  assert.notEqual((await call("/api/friends/1")).friend.resume, "lost");
  assert.equal((await call("/api/friends/1")).friend.workplace, null);
  assert.equal((await call("/api/friends/1")).friend.city, null);
});

test("删除好友关系不会删除共享人物，也不会误删非好友", async () => {
  assert.equal((await call("/api/friends/2", "DELETE")).status, 404);
  assert.equal((await call("/api/friends/3", "DELETE")).status, 200);
  assert.equal((await call("/api/friends/3", "DELETE")).status, 404);
  assert.deepEqual(await sql.query("SELECT id, name FROM people WHERE id IN (2,3) ORDER BY id"),
    [{ id: 2, name: "B" }, { id: 3, name: null }]);
});

test("履历拒绝非法日期、倒序、空白名称和未知类型", async () => {
  for (const bad of [
    { start_date: "2023-02-29" }, { end_date: "2025-13" }, { end_date: "2024-00-00" },
    { end_date: "2024-01" }, { title: "  " }, { kind: "other" },
  ]) {
    const result = await call("/api/resume", "POST", { start_date: "2024-02", title: "A", ...bad });
    assert.equal(result.status, 400, JSON.stringify(bad));
  }
});

test("履历增改删、完整表单校验和混合精度日期", async () => {
  const body = { kind: "work", start_date: "2024-02-29", end_date: "2024", title: " A " };
  const { entry } = await call("/api/resume", "POST", body);
  assert.equal(entry.title, "A");
  const path = "/api/resume/" + entry.id;
  assert.equal((await call(path, "PATCH", { title: "B" })).status, 404);
  assert.equal((await call(path, "PUT", { title: "B" })).status, 400);
  assert.equal((await call(path, "PUT", { ...body, end_date: "2024-01" })).status, 400);
  const result = await call(path, "PUT", { ...body, title: "B", end_date: "" });
  assert.equal(result.entry.end_date, null);
  assert.equal((await call("/api/resume")).resume[0].title, "B");
  assert.equal((await call(path, "DELETE")).ok, true);
  assert.equal((await call(path, "DELETE")).status, 404);
});

test("iOS 编辑履历用 PUT，切回至今时省略 end_date 仍会清空旧日期", async () => {
  const form = { id: 0, kind: "work", start_date: "2024-02", title: "公司", subtitle: "开发", detail: "" };
  const { entry } = await call("/api/resume", "POST", { ...form, end_date: "2025" });
  assert.equal(entry.end_date, "2025");
  const path = "/api/resume/" + entry.id;
  const edit = { ...form, id: entry.id, title: "新公司" };
  const result = await call(path, "PUT", edit);
  assert.equal(result.status, 200);
  assert.deepEqual(result.entry, { ...edit, end_date: null });
  assert.deepEqual((await call("/api/resume")).resume.find(row => row.id === entry.id), result.entry);
  assert.equal((await call(path, "DELETE")).ok, true);
  assert.equal((await call(path, "PUT", edit)).status, 404);
});
