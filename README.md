# 朋友

原生 iPhone 应用，支持 iOS 17 及以上版本。SwiftUI 客户端提供联系人搜索、详情、拨号和号码复制，支持编辑个人教育和工作经历。技术文档和[公开博客](https://friends.tuqingyu.xyz/blog/)共用本站内容，无需登录。数据服务使用 Cloudflare Workers 和 Neon PostgreSQL。

## 安装和发布

从 [GitHub Releases](https://github.com/Tokeiyo929/friends-app/releases/latest) 下载 `friends-unsigned.ipa`，用 Sideloadly 等工具重新签名并安装。包内没有开发者证书、描述文件或访问密码。

向 `main` 推送 `ios/`、`tests/` 或 iOS 工作流的变更，或手动运行 **Build Friends iOS**。编译、核心测试、模拟器自测和截图巡访通过后，主分支自动创建指向构建提交的 `ipa-<运行编号>` Release。其他分支手动运行只生成 Actions 构件。截图和日志在 `smoke-screenshots`，IPA 在 `friends-unsigned-ipa`。历史 Release 保留。

## iOS 开发和验证

用 Xcode 16 或以上版本打开 `ios/Friends.xcodeproj`，选择 Friends 和 iPhone 模拟器。首次构建需要联网解析 MarkdownUI。真机调试需在 Signing & Capabilities 选择团队，必要时修改 Bundle ID。默认服务地址为 `https://friends.tuqingyu.xyz`，联调时可在 `Models.swift` 的 `ServiceURL` 中替换为测试 Worker 的 HTTPS 地址。

在仓库根目录运行核心回归和模拟器巡访。巡访脚本使用 Node.js 22 以上版本构建博客，再把同一份目录、正文和图片复制到模拟器的临时目录。指定一台已启动的 iPhone 模拟器。

```sh
swiftc ios/Friends/{Models,Regions}.swift tests/CoreTests.swift -o /tmp/friends-tests
/tmp/friends-tests
xcrun simctl list devices available
export UDID='替换为模拟器 UDID'
xcodebuild -project ios/Friends.xcodeproj -scheme Friends -configuration Debug \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath ios/build
xcrun simctl install "$UDID" ios/build/Build/Products/Debug-iphonesimulator/Friends.app
bash tests/run_simulator_tests.sh "$UDID"
```

Debug 参数 `-autoTest` 验证会话失效、过期请求、坏响应、履历增删改及每篇博客的读取和分段，`-autoSmoke` 使用真实导航打开各页。两种模式都使用隔离的 URLProtocol 数据和内存凭据。检查 `smoke/` 中的 11 张截图，特别留意 `article.png` 的正文和表格、`code.png` 的代码块及 `contents.png` 的当前章节。Release 不编入测试入口。

### 原生文章阅读页

阅读页使用 SwiftUI 和 MarkdownUI。标题、段落与引用的间距以 [MarkdownUI 的 DocC 主题](https://github.com/gonzalezreal/swift-markdown-ui/blob/5f613358148239d0292c0cef674a3c2314737f9e/Sources/MarkdownUI/Theme/Theme%2BDocC.swift) 为起点，按中文正文调整。表格独立横滑和代码复制参考 [VitePress 的文档样式](https://github.com/vuejs/vitepress/blob/v1.6.4/src/client/theme-default/styles/components/vp-doc.css)，章节跳转与翻页参考其[移动端目录](https://github.com/vuejs/vitepress/blob/v1.6.4/src/client/theme-default/components/VPLocalNavOutlineDropdown.vue)和[页尾导航](https://github.com/vuejs/vitepress/blob/v1.6.4/src/client/theme-default/components/VPDocFooter.vue)。

在右上角的阅读选项中调整正文字号或分享原文。字号选择保存在本机，随系统动态字体缩放。点按正文配图打开全屏预览，支持双击和双指缩放。

## 博客与技术文档

博客源码和[发文工具](blog/README.md)位于 `blog/`，初始内容来自原博客提交 `d3aefd6`。后续在这个仓库维护文章和产品。新稿放到本地 `blog/drafts/`，发布后提交生成的页面、Markdown、目录和图片。更新文章只需重新部署 Worker。

```sh
python -m pip install -r blog/requirements.txt
python blog/create_post.py --rebuild
npm test
npm run deploy
```

Wrangler 在预览和部署前运行 `scripts/build-blog.mjs`，将公开文件放到 `.wrangler/site/blog/`。构建时按 `products.json` 的产品名和别名关联 `posts-config.json` 中的文章，按立项月份排列产品，生成原生目录。网页和 App 读取同一份去除头部元数据的 Markdown、截图与图标。App 支持搜索、图集、章节目录和产品内翻页，未归组的手记按全站顺序翻页。网页批注保存在浏览器中。

## Worker 开发和部署

使用 Node.js 22 或更高版本。在未跟踪的 `.dev.vars` 中配置测试库的 `DATABASE_URL` 和 `CONTACTS_PIN`。测试使用内存 PostgreSQL（PGlite）运行实际 SQL，无需线上凭据。

```sh
npm ci
npm test
npx wrangler deploy --dry-run
npm run dev
```

`scripts/create_resume_table.mjs` 从环境变量读取 `DATABASE_URL`，默认只检查表结构，传入 `--apply` 才会建表或迁移。旧表迁移会删除 `period` 和 `sort_order`，执行前先备份并核对日期。

`Check Worker` 工作流只测试和预检。首次发布时用 `npx wrangler secret put` 分别设置 `DATABASE_URL` 和 `CONTACTS_PIN`，核对共享表结构后用 `npm run deploy` 部署。IPA 发布不会修改线上 Worker 或数据库。

## API 约定

`POST /api/login` 接收 `{"pin":"…"}`。其他 `/api/` 请求使用 `X-Pin`。iOS 使用本机钥匙串保存 PIN，退出登录或收到私有接口的 401 时清空凭据与私有页面数据。

| 路径 | 方法 | 说明 |
| --- | --- | --- |
| `/api/friends` | GET | 返回 id、姓名、电话、头像和添加时间，客户端排序、搜索，使用原生列表按需渲染 |
| `/api/friends/:id` | GET、PATCH、DELETE | 详情含地区、描述、备注及好友履历。修改仅限好友，删除只解除好友关系，保留共享的 people 行 |
| `/api/resume` | GET、POST | 个人履历按教育和工作分组，同组按开始日期倒序 |
| `/api/resume/:id` | PUT、DELETE | PUT 提交完整表单，省略结束日期表示至今 |
| `/blog/catalog.json`、`/blog/postN.md` | GET | 公开目录和正文，客户端不发送 PIN |

人物资料与 contacts-app 共用 `people` 表，好友关系通过 `friends.id = people.id` 关联。`friends.resume` 是好友资料，个人时间线单独存放在 `resume` 表。个人履历支持年、年月或完整日期，结束时间为空表示至今。
