# friends-app 朋友

独立展示微信好友（非亲人）的应用。数据存 Neon Postgres 的 `friends` 表（与 contacts-app 同库，由 `split_family_friends.mjs` 从 contacts 表迁出）。

## 结构

- `src/worker.js` — Cloudflare Worker：网页 + API（`/api/login`、`/api/friends`）
- `miniprogram/` — 微信小程序（列表 + 详情），appid 与 contacts-app / outfit-scorer 共用
- `ci/upload-miniprogram.mjs` — miniprogram-ci 上传，默认 **robot 2**（contacts-app 用 robot 1，互不覆盖开发版）

## 域名

- 自定义域：`friends.tuqingyu.xyz`（Cloudflare custom domain，部署时自动建 DNS/证书）
- 兜底：`friends-app.keiyokaze.workers.dev`（workers_dev: true）

## 部署

```bash
npm install
npx wrangler secret put DATABASE_URL   # Neon 连接串
npx wrangler secret put CONTACTS_PIN   # 访问密码（与 contacts-app 同机制，值独立）
npm run deploy
```

## 上传小程序

```bash
npm run upload:mp   # = node ci/upload-miniprogram.mjs --private-key-path ci/profiles/*.key --robot 2
```

密钥放 `ci/profiles/private.wxd40973d90aa34b31.key`（gitignore，勿提交）。

## 注意

- 小程序正式使用需在 mp.weixin.qq.com 把 `https://friends.tuqingyu.xyz` 加入 request 合法域名
- 同一 appid 只能有一个体验版：contacts-app 与 friends-app 切换体验版需在「版本管理」重新选择对应开发版
