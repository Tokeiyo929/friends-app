import { test, beforeEach, afterEach } from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";

const require = createRequire(import.meta.url);
const api = require("../miniprogram/utils/api");
const towxml = require("../miniprogram/towxml");
const pages = [];
const requests = [];
let pin, stops, modal, tab;

beforeEach(() => {
  pin = "";
  stops = 0;
  requests.length = 0;
  global.wx = {
    getStorageSync: () => pin,
    setStorageSync: (_, value) => { pin = value; },
    removeStorageSync: () => { pin = ""; },
    request: (opts) => requests.push(opts),
    stopPullDownRefresh: () => stops++,
    switchTab: (opts) => { tab = opts.url; },
    showModal: (opts) => { modal = opts; },
    showToast() {},
  };
});

afterEach(() => {
  for (const page of pages.splice(0)) {
    if (page._unsubscribe) page.onUnload();
  }
  delete global.wx;
  delete global.Page;
});

function page(path) {
  let instance;
  global.Page = (definition) => {
    instance = {
      ...definition,
      setData(changes) {
        for (const [key, value] of Object.entries(changes)) {
          const parts = key.replace(/\[(\d+)\]/g, ".$1").split(".");
          const last = parts.pop();
          const parent = parts.reduce((obj, k) => obj[k], this.data);
          parent[last] = structuredClone(value);
        }
      },
    };
  };
  const file = require.resolve("../miniprogram/pages/" + path);
  delete require.cache[file];
  require(file);
  pages.push(instance);
  return instance;
}

const event = (dataset, value) => ({ currentTarget: { dataset }, detail: { value } });
const respond = (data, statusCode = 200) => requests.shift().success({ statusCode, data });

test("页面 WXML 事件都有可调用的处理方法", () => {
  for (const path of require("../miniprogram/app.json").pages) {
    const instance = page(path.replace("pages/", ""));
    const wxml = readFileSync("miniprogram/" + path + ".wxml", "utf8");
    for (const [, name] of wxml.matchAll(/(?:bind|catch)\w+="(\w+)"/g)) {
      assert.equal(typeof instance[name], "function", path + " " + name);
    }
  }
});

test("未登录下拉不发请求，登录后切回履历可直接查看，退出清除私有数据", async () => {
  const resume = page("resume/resume");
  const index = page("index/index");
  resume.onLoad();
  index.onLoad();
  resume.onShow();
  await index.onPullDownRefresh();
  assert.equal(requests.length, 0);
  resume.goLogin();
  assert.equal(tab, "/pages/index/index");
  index.onPinInput(event({}, "123"));
  const login = index.doLogin();
  index.doLogin();
  assert.equal(requests.length, 1);
  assert.equal(requests[0].header["X-Pin"], undefined);
  respond({ ok: true });
  await new Promise(setImmediate);
  assert.equal(requests[0].header["X-Pin"], "123");
  respond({ friends: [{ id: 1, name: "A" }] });
  await login;
  const loading = resume.onShow();
  respond({ resume: [{ id: 2, kind: "edu", title: "B", start_date: "2000" }] });
  await loading;
  assert.equal(resume.data.total, 1);
  resume.openForm(event({ id: 2 }));
  index.logout();
  assert.equal(resume.data.form, null);
  assert.deepEqual(resume.data.sections, []);
  assert.equal(index.data.items.length, 0);
  assert.equal(pin, "");
});

test("联系人按时间排序、空姓名兜底、分批渲染、全量搜索和刷新去重", async () => {
  pin = "test";
  const index = page("index/index");
  index.onLoad();
  const loading = index.onShow();
  const refresh = index.onPullDownRefresh();
  assert.equal(stops, 0);
  assert.equal(requests.length, 1);
  const friends = Array.from({ length: 80 }, (_, id) => ({ id: id + 1, name: "A" + id, avatar_url: "url" }));
  friends.push({ id: 81, name: null, phone: "10086" }, { id: 82, name: "B", added_at: "2020-01-01" });
  respond({ friends });
  await Promise.all([loading, refresh]);
  assert.equal(stops, 1);
  assert.equal(index.data.items.length, 40);
  assert.equal(index.data.items[0].name, "B");
  index.onReachBottom();
  index.onReachBottom();
  assert.equal(index.data.items.length, 82);
  assert.equal(index.data.items[0].search, undefined);
  index.onSearch(event({}, "10086"));
  assert.equal(index.data.items[0].name, "(未命名)");
  index.onSearch(event({}, "a79"));
  index.onAvatarError(event({ id: 82, index: 0 }));
  assert.equal(index.data.items[0].avatar, "url");
  index.onAvatarError(event({ id: 80, index: 0 }));
  index.clearSearch();
  index.onSearch(event({}, "A79"));
  assert.equal(index.data.items[0].avatar, "");
  index.onShow();
  assert.equal(requests.length, 0);
});

test("401 清空私有页面，旧请求迟到不会覆盖新登录", async () => {
  pin = "old";
  const index = page("index/index");
  const resume = page("resume/resume");
  index.onLoad();
  resume.onLoad();
  const old = index.onShow();
  const loading = resume.onShow();
  const oldRequest = requests.shift();
  respond({}, 401);
  await loading;
  assert.equal(index.data.loggedIn, false);
  assert.equal(resume.data.loggedIn, false);
  const login = api.login("new");
  respond({ ok: true });
  await login;
  const fresh = index.onShow();
  respond({ friends: [{ id: 7, name: "new" }] });
  await fresh;
  oldRequest.success({ statusCode: 200, data: { friends: [] } });
  await old;
  assert.equal(index.data.total, 1);
  assert.equal(pin, "new");
});

test("履历编辑校验、防重复保存、失败保留输入、成功后不重拉，删除需确认", async () => {
  pin = "test";
  const resume = page("resume/resume");
  resume.onLoad();
  const loading = resume.onShow();
  const entry = { id: 1, title: "old", kind: "work", start_date: "2020-03" };
  respond({ resume: [entry] });
  await loading;
  resume.toggleEdit();
  resume.openForm(event({ id: 1 }));
  resume.onField(event({ field: "end" }, "2020-02"));
  await resume.saveForm();
  assert.match(resume.data.formErr, /早于/);
  assert.equal(requests.length, 0);
  resume.clearEnd();
  resume.onField(event({ field: "title" }, "new"));
  const first = resume.saveForm();
  resume.saveForm();
  resume.cancelForm();
  assert.equal(requests.length, 1);
  assert.equal(requests[0].method, "PUT");
  requests.shift().fail();
  await first;
  assert.equal(resume.data.form.title, "new");
  const retry = resume.saveForm();
  respond({ entry: { ...entry, title: "new" } });
  await retry;
  assert.equal(resume.data.sections[1].entries[0].title, "new");
  assert.equal(requests.length, 0);
  resume.delEntry(event({ id: 1 }));
  await modal.success({ confirm: false });
  assert.equal(requests.length, 0);
  resume.delEntry(event({ id: 1 }));
  const deletion = modal.success({ confirm: true });
  assert.equal(requests[0].method, "DELETE");
  respond({ ok: true });
  await deletion;
  assert.equal(resume.data.total, 0);
  assert.equal(requests.length, 0);
});

test("公开文章不携带 PIN，失败不登出，刷新失败后可重试", async () => {
  pin = "private";
  const blog = page("blog/index");
  const load = blog.onLoad();
  assert.equal(requests[0].header["X-Pin"], undefined);
  respond({}, 401);
  await load;
  assert.equal(pin, "private");
  assert.ok(blog.data.loadErr);
  const refresh = blog.onPullDownRefresh();
  respond({ posts: [{ id: 1 }] });
  await refresh;
  assert.equal(stops, 1);
  assert.equal(blog.data.posts.length, 1);
});

test("精简文章保留标题、代码高亮、图片和表格渲染节点", () => {
  const md = "# Hello\n\n```js\nconst x = 2;\n```\n\n![p](photo.png)\n\n| A | B |\n|---|---|\n|1|2|";
  const options = { base: "https://example.org/" };
  const full = towxml(md, "markdown", options);
  const compact = towxml(md, "markdown", { ...options, eventData: false });
  const rendered = JSON.stringify(compact);
  assert.match(rendered, /hljs-keyword/);
  assert.match(rendered, /https:\/\/example.org\/photo.png/);
  assert.match(rendered, /h2w__table/);
  assert.equal(rendered, JSON.stringify(full, (key, value) => key === "_e" ? undefined : value));
  assert.ok(rendered.length < JSON.stringify(full).length / 2);
});

test("过期会话的 401 不会清掉重新登录的凭据", async () => {
  pin = "old";
  const pending = api.getFriend(1);
  const oldRequest = requests.shift();
  api.logout();
  const login = api.login("new");
  respond({ ok: true });
  await login;
  oldRequest.success({ statusCode: 401, data: {} });
  await assert.rejects(pending, { stale: true });
  assert.equal(pin, "new");
});

test("详情直达需要登录，重复加载只发一次请求，失效后回登录页", async () => {
  tab = "";
  page("detail/detail").onLoad({ id: "1" });
  assert.equal(tab, "/pages/index/index");
  assert.equal(requests.length, 0);
  pin = "test";
  tab = "";
  const detail = page("detail/detail");
  const loading = detail.onLoad({ id: "1" });
  detail.load();
  assert.equal(requests.length, 1);
  respond({}, 401);
  await loading;
  assert.equal(tab, "/pages/index/index");
  assert.equal(pin, "");
});

test("新增履历按开始日期倒序插入，编辑中下拉不覆盖表单", async () => {
  pin = "test";
  const resume = page("resume/resume");
  resume.onLoad();
  const loading = resume.onShow();
  respond({ resume: [{ id: 1, kind: "edu", start_date: "2001", title: "A" }] });
  await loading;
  resume.toggleEdit();
  resume.openForm(event({ kind: "edu" }));
  resume.onField(event({ field: "title" }, "B"));
  resume.onField(event({ field: "start" }, "2010-02"));
  await resume.onPullDownRefresh();
  assert.equal(requests.length, 0);
  assert.equal(resume.data.form.title, "B");
  const saving = resume.saveForm();
  assert.equal(requests[0].method, "POST");
  respond({ entry: { id: 2, ...requests[0].data } });
  await saving;
  assert.deepEqual(resume.data.sections[0].entries.map((r) => r.title), ["B", "A"]);
  assert.equal(resume.data.form, null);
});
