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

// 原生目录沿用网页的排序与别名映射，产品内的文章顺序和网页一致。
const catalog = {
  versions,
  posts,
  products: products.map(product => ({
    ...product, post_ids: (groups.get(product.name) ?? []).map(post => post.id),
  })),
};
writeFileSync(join(site, "catalog.json"), JSON.stringify(catalog));
console.log(`Blog: ${products.length} products, ${posts.length} posts`);
