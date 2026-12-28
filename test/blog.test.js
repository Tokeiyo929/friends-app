import { test } from "node:test";
import { createHash } from "node:crypto";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { handle } from "../src/worker.js";
import { parseProducts, groupPosts, articleBody } from "../blog/assets/js/catalog.js";
import "../scripts/build-blog.mjs";

const file = path => new URL("../.wrangler/site" + path, import.meta.url);
const get = (path, assets = {
  fetch(input) {
    const url = new URL(input.url ?? input);
    assert.equal(url.origin, "https://local");
    return existsSync(file(url.pathname))
      ? new Response(readFileSync(file(url.pathname))) : new Response(null, { status: 404 });
  },
}) => handle(new Request("https://local" + path), { ASSETS: assets });

test("博客目录包含已发布文章、产品顺序和图集，不打包草稿与脚本", async () => {
  const home = await get("/blog/");
  assert.match(await home.text(), /product-list/);
  assert.equal((await get("/blog")).status, 308);
  for (const path of ["drafts", "tests", "publishing", "create_post.py", "README.md"]) {
    assert.equal(existsSync(file("/blog/" + path)), false);
  }
  const { posts, products } = JSON.parse(readFileSync(file("/blog/catalog.json")));
  assert.deepEqual(posts, JSON.parse(readFileSync(file("/blog/posts-config.json"))).posts);
  const web = parseProducts(JSON.parse(readFileSync(file("/blog/products.json"))));
  assert.deepEqual(products.map(p => p.name), web.products.map(p => p.name));
  for (const product of products) {
    assert.deepEqual(product.post_ids, posts.filter(p => web.names.get(p.project) === product.name).map(p => p.id));
    for (const shot of product.images ?? []) {
      for (const path of [shot.src, shot.preview].filter(Boolean)) assert.ok(existsSync(file("/blog/" + path)), path);
    }
  }
  for (const { id } of posts) {
    const raw = readFileSync(new URL(`../blog/post${id}.md`, import.meta.url), "utf8");
    const markdown = readFileSync(file("/blog/post" + id + ".md"), "utf8");
    assert.equal(markdown, articleBody(raw).trim().replaceAll("\r\n", "\n"));
    assert.ok(existsSync(file("/blog/post" + id + ".html")));
  }
});

test("目录指纹匹配已发布正文、正文配图、产品图标和图集", () => {
  const { posts, products, versions } = JSON.parse(readFileSync(file("/blog/catalog.json")));
  const verify = path => {
    const bytes = readFileSync(file("/blog/" + path));
    assert.equal(versions[path], createHash("sha256").update(bytes).digest("hex"), path);
    return bytes;
  };
  for (const { id } of posts) {
    const text = verify(`post${id}.md`).toString();
    for (const [, src] of text.matchAll(/!\[[^\]]*\]\(([^)]+)\)/g)) verify(src);
  }
  for (const product of products) {
    if (product.icon) verify(product.icon);
    for (const { src, preview } of product.images ?? []) {
      verify(src);
      if (preview) verify(preview);
    }
  }
});

test("作品集仅发布选中的项目、独立简介与对应的图片指纹", () => {
  const result = JSON.parse(readFileSync(file("/blog/portfolio.json")));
  assert.deepEqual(Object.keys(result).sort(), ["products", "versions"]);
  const selection = JSON.parse(readFileSync(new URL("../blog/portfolio.json", import.meta.url)));
  const web = parseProducts(JSON.parse(readFileSync(file("/blog/products.json"))));
  const included = web.products.filter(p => Object.hasOwn(selection, p.name));
  assert.deepEqual(result.products.map(p => p.name), included.map(p => p.name));
  const expected = {};
  for (const p of result.products) {
    assert.equal(p.intro, selection[p.name].intro);
    assert.doesNotMatch(JSON.stringify(p), /手记|博客|post_ids|\.md"/);
    assert.deepEqual(p.images, included.find(item => item.name === p.name).images);
    for (const path of [p.icon, p.qr, p.douyin_qr, ...p.images.flatMap(i => [i.src, i.preview])].filter(Boolean)) {
      expected[path] = createHash("sha256").update(readFileSync(file("/blog/" + path))).digest("hex");
    }
  }
  assert.deepEqual(result.versions, expected);
});

test("产品别名归组，保留其他手记，拒绝重复的别名", () => {
  const product = { name: "新名", aliases: ["旧名"], tags: [] };
  const { names } = parseProducts({ products: [product] });
  const posts = [{ project: "旧名" }, { project: "其他" }, { project: "新名" }];
  const groups = groupPosts(posts, names);
  assert.deepEqual(groups.get("新名"), [posts[0], posts[2]]);
  assert.deepEqual(groups.get(""), [posts[1]]);
  assert.throws(() => parseProducts({ products: [product, { name: "旧名" }] }));
});

test("未知地址显示博客 404，发布时保留正文中的分隔线", async () => {
  assert.equal((await get("/blog/unknown")).status, 404);
  assert.equal(articleBody("---\r\ntitle: A\r\n---\r\nHello"), "Hello");
  assert.equal(articleBody("---\n正文\n---\n"), "---\n正文\n---\n");
});
