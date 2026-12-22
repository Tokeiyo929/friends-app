# 朋友

微信小程序包含联系人、个人履历、技术文档三个标签页。Cloudflare Worker 提供 API，数据存储在 Neon PostgreSQL。技术文档来自公开的 [GitHub Pages 博客](https://tokeiyo929.github.io/blog/)。

## 本地开发与验证

使用 Node.js 22 或更高版本。

```sh
npm ci
npm test
npx wrangler deploy --dry-run
npm run dev
```

- `npm test` 用内存 PostgreSQL（PGlite）运行实际 SQL，用模拟的微信接口测试页面交互，无需线上凭据。
- 本地 Worker 通过未跟踪的 `.dev.vars` 获取 `DATABASE_URL` 和 `CONTACTS_PIN`。请使用测试库。公开文档接口无需这两项配置。
- 微信开发者工具导入 `miniprogram/`。默认请求 `https://friends.tuqingyu.xyz`，本地联调需将 `miniprogram/utils/api.js` 的 `BASE` 临时改为本地 Worker 地址。真机测试需要可访问的 HTTPS 域名。
- `scripts/create_resume_table.mjs` 从环境变量读取 `DATABASE_URL`。默认只检查表结构，传入 `--apply` 才会建表或迁移。旧表迁移会删除 `period` 和 `sort_order`，执行前先备份并核对日期。

## 代码与数据

| 模块 | 职责 |
| --- | --- |
| `src/worker.js`、`src/http.js` | 路由、PIN 校验、请求解析和错误响应 |
| `src/friends.js` | 联系人列表、详情和好友关系维护 |
| `src/resume.js` | 个人履历的增删改查 |
| `src/blog.js` | 读取文章目录和 Markdown，单个 Worker 实例缓存最多 64 项，每项 10 分钟 |
| `miniprogram/utils/` | 请求与会话、页面加载、显示格式和前后端共用的日期校验 |
| `miniprogram/pages/` | 页面状态、事件和视图 |
| `miniprogram/towxml/` | 内置 Markdown 渲染器。文档页通过 `eventData: false` 跳过未使用的事件副本 |

## API 约定

`POST /api/login` 接收 `{"pin":"…"}`。其他 `/api/` 请求使用 `X-Pin`。小程序沿用本地存储 PIN 的方式，退出登录或收到私有接口的 401 时清空凭据与私有页面数据。

| 路径 | 方法 | 说明 |
| --- | --- | --- |
| `/api/friends` | GET | 返回 id、姓名、电话、头像和添加时间，客户端排序、搜索并按 40 条分批渲染 |
| `/api/friends/:id` | GET、PATCH、DELETE | 详情含地区、描述、备注及好友履历。修改仅限好友，删除只解除好友关系，保留共享的 people 行 |
| `/api/resume` | GET、POST | 个人履历按教育和工作分组，同组按开始日期倒序 |
| `/api/resume/:id` | PUT、PATCH、DELETE | 小程序使用 PUT 提交完整表单，兼容其他客户端的 PATCH 部分更新 |
| `/blog/api/posts`、`/blog/api/post/:id` | GET | 公开目录和正文，客户端不发送 PIN |

人物资料与 contacts-app 共用 `people` 表，好友关系通过 `friends.id = people.id` 关联。`friends.resume` 是好友资料，个人时间线单独存放在 `resume` 表。个人履历支持年、年月或完整日期，结束时间为空表示至今。

## 发布

先核对共享表结构和 Worker 密钥，部署支持 PUT 的 Worker 后再更新小程序。正式使用需将 `https://friends.tuqingyu.xyz` 加入微信 request 合法域名。

```sh
npx wrangler secret put DATABASE_URL
npx wrangler secret put CONTACTS_PIN
npm run deploy
```

上传需安装 `miniprogram-ci`，并将密钥放在 `ci/profiles/private.wxd40973d90aa34b31.key`。运行 `npm run upload:mp` 上传至 robot 2。此 AppID 与其他项目共用，同一时间只能有一个体验版。

## 开源实现对照

- [微信 API 类型定义](https://github.com/wechat-miniprogram/api-typings/blob/f0ebbc3392b6abd50d1edf5f7bd1784d4f62137f/types/wx/lib.wx.api.d.ts#L11090-L11098)列出了 wx.request 支持的请求方法。
- [微信小程序示例](https://github.com/wechat-miniprogram/miniprogram-demo/blob/5953806cf13ce8318dd02785e821f6856173135d/miniprogram/packageAPI/pages/page/pull-down-refresh/pull-down-refresh.js)和 [TDesign 下拉刷新](https://github.com/Tencent/tdesign-miniprogram/blob/5bd8700489f4815d19543cc469100fdb83bff594/packages/components/pull-down-refresh/_example/base/index.js)展示刷新状态控制，本项目在请求完成后结束刷新。
- [TDesign 搜索组件](https://github.com/Tencent/tdesign-miniprogram/blob/5bd8700489f4815d19543cc469100fdb83bff594/packages/components/search/search.ts)的输入和清空操作都会更新搜索结果。
- [Neon Serverless 驱动](https://github.com/neondatabase/serverless/blob/f5efb67c5ddbb3ff7425d0d0b77cfdec4fc00d19/CONFIG.md)说明了默认返回行和事务行为。写入通过 RETURNING 判断记录是否存在。
