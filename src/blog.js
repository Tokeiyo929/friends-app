import { notFound } from "./http.js";

// Workers Assets 直接提供文章、目录和图片。保留 .html 链接并给缺失页面返回博客的 404。
export async function blog(request, assets) {
  const url = new URL(request.url);
  if (!["GET", "HEAD"].includes(request.method)) return notFound();
  if (url.pathname === "/blog") {
    url.pathname = "/blog/";
    return Response.redirect(url, 308);
  }
  if (url.pathname === "/blog/") {
    url.pathname = "/blog/index.html";
    return assets.fetch(new Request(url, request));
  }
  const page = await assets.fetch(new URL("/blog/404.html", url).href);
  return new Response(request.method === "HEAD" ? null : page.body, { status: 404, headers: page.headers });
}
