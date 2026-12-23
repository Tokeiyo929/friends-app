# 朋友

原生 iPhone 应用，支持 iOS 17 及以上版本。SwiftUI 客户端提供联系人搜索、详情、拨号和号码复制，支持编辑个人教育和工作经历。技术文档来自[公开博客](https://tokeiyo929.github.io/blog/)，无需登录。数据服务使用 Cloudflare Workers 和 Neon PostgreSQL。

## 安装和发布

从 [GitHub Releases](https://github.com/Tokeiyo929/friends-app/releases/latest) 下载 `friends-unsigned.ipa`，用 Sideloadly 等工具重新签名并安装。包内没有开发者证书、描述文件或访问密码。

向 `main` 推送 `ios/`、`tests/` 或 iOS 工作流的变更，或手动运行 **Build Friends iOS**。编译、核心测试、模拟器自测和截图巡访通过后，主分支自动创建指向构建提交的 `ipa-<运行编号>` Release。其他分支手动运行只生成 Actions 构件。截图和日志在 `smoke-screenshots`，IPA 在 `friends-unsigned-ipa`。历史 Release 保留。

## iOS 开发和验证

用 Xcode 16 或以上版本打开 `ios/Friends.xcodeproj`，选择 Friends 和 iPhone 模拟器。首次构建需要联网解析 MarkdownUI。真机调试需在 Signing & Capabilities 选择团队，必要时修改 Bundle ID。默认服务地址为 `https://friends.tuqingyu.xyz`，联调时可在 `API.swift` 中替换为测试 Worker 的 HTTPS 地址。

在仓库根目录运行核心回归和模拟器巡访。指定一台已启动的 iPhone 模拟器。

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

Debug 参数 `-autoTest` 验证会话失效、过期请求、坏响应和履历增删改，`-autoSmoke` 使用真实导航打开各页。两种模式都使用隔离的 URLProtocol 数据和内存凭据。检查 `smoke/` 中的 9 张截图，注意长名称、空头像、日期、表单和代码块。Release 不编入测试入口。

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
| `/api/resume/:id` | PUT、PATCH、DELETE | iOS 使用 PUT 提交完整表单，兼容其他客户端的 PATCH 部分更新 |
| `/blog/api/posts`、`/blog/api/post/:id` | GET | 公开目录和正文，客户端不发送 PIN |

人物资料与 contacts-app 共用 `people` 表，好友关系通过 `friends.id = people.id` 关联。`friends.resume` 是好友资料，个人时间线单独存放在 `resume` 表。个人履历支持年、年月或完整日期，结束时间为空表示至今。
