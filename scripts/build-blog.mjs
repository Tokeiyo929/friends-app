import { createHash } from "node:crypto";
import { copyFileSync, cpSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { join } from "node:path";
import { articleBody, groupPosts, parsePosts, parseProducts } from "../blog/assets/js/catalog.js";

const source = fileURLToPath(new URL("../blog/", import.meta.url));
const output = fileURLToPath(new URL("../.wrangler/site/", import.meta.url));
const site = join(output, "blog");
const read = file => JSON.parse(readFileSync(join(source, file), "utf8"));
const { posts } = parsePosts(read("posts-config.json"));
const { products, names } = parseProducts(read("products.json"));
const groups = groupPosts(posts, names);

// 只发布网站文件和目录中登记的文章，避免把草稿、脚本或过期页面带到线上。
rmSync(output, { recursive: true, force: true });
mkdirSync(site, { recursive: true });
for (const dir of ["assets", "images", "vendor"]) {
  cpSync(join(source, dir), join(site, dir), { recursive: true });
}
const files = ["index.html", "404.html", "favicon.svg", "robots.txt",
  "posts-config.json", "products.json", "rss.xml", "sitemap.xml"];
for (const { id } of posts) {
  const file = `post${id}.md`;
  const body = articleBody(readFileSync(join(source, file), "utf8")).trim().replaceAll("\r\n", "\n");
  if (!body) throw new Error(`${file} 正文为空`);
  writeFileSync(join(site, file), body);
  files.push(`post${id}.html`);
}
for (const file of files) copyFileSync(join(source, file), join(site, file));
copyFileSync(join(site, "robots.txt"), join(output, "robots.txt"));

// 对最终发布的字节计算指纹，同名文件被替换时只更新改动的内容。
const versions = {};
for (const path of readdirSync(site, { recursive: true }).sort()) {
  if (/\.(?:md|png|jpe?g|gif|webp|avif|heic)$/i.test(path)) {
    versions[path.replaceAll("\\", "/")] = createHash("sha256").update(readFileSync(join(site, path))).digest("hex");
  }
}

// 公开博客目录沿用网页的排序与别名映射。
const catalog = {
  versions,
  posts,
  products: products.map(product => ({
    ...product, post_ids: (groups.get(product.name) ?? []).map(post => post.id),
  })),
};
writeFileSync(join(site, "catalog.json"), JSON.stringify(catalog));

// 作品集单独选品，只发送展示所需的字段和图片指纹。
const selection = read("portfolio.json");
const portfolio = { products: [], versions: {} };
for (const { name, title, start, tags, images, icon, link, qr, douyin_qr } of products) {
  if (!Object.hasOwn(selection, name)) continue;
  const { genre, intro } = selection[name];
  if (!genre?.trim() || !intro?.trim() || !images?.length) throw new Error(`作品信息不完整：${name}`);
  portfolio.products.push({ name, title, start, genre, intro, tags, images, icon, link, qr, douyin_qr });
  for (const path of [icon, qr, douyin_qr, ...images.flatMap(image => [image.src, image.preview])].filter(Boolean)) {
    if (!versions[path]) throw new Error(`作品图片缺失：${path}`);
    portfolio.versions[path] = versions[path];
  }
}
if (portfolio.products.length !== Object.keys(selection).length) throw new Error("作品集包含未登记的产品名");
writeFileSync(join(site, "portfolio.json"), JSON.stringify(portfolio));
console.log(`Blog: ${products.length} products, ${posts.length} posts`);
