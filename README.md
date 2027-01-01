# 朋友

原生 iPhone 应用，支持 iOS 17 及以上版本。SwiftUI 客户端提供联系人搜索、详情、拨号和号码复制，支持编辑个人教育和工作经历。作品集展示游戏简介、截图和平台入口。[技术博客](https://friends.tuqingyu.xyz/blog/)在浏览器中独立阅读。数据服务使用 Cloudflare Workers 和 Neon PostgreSQL。

在联系人详情点“认识于”或“当前工作单位”，可以分别填写、修改和清空。联系人按“认识于”分组，留空归入“未分组”。当前工作单位会显示在姓名下方，支持搜索，修改单位不改变分组。

## 安装和发布

从 [GitHub Releases](https://github.com/Tokeiyo929/friends-app/releases/latest) 下载 `friends-unsigned.ipa`，用 Sideloadly 等工具重新签名并安装。包内没有开发者证书、描述文件或登录凭据。

联系人和履历只允许知序已配置的机主手机号登录。输入中国大陆手机号，获取 6 位短信验证码，5 分钟内完成登录。验证码至少间隔 60 秒发送，每 24 小时最多 5 次。再次登录会替换上一次的“朋友”会话，知序的登录状态不受影响。作品集无需登录。

向 `main` 推送 `ios/`、`tests/` 或 iOS 工作流的变更，或手动运行 **Build Friends iOS**。编译、核心测试、模拟器自测和截图巡访通过后，主分支自动创建指向构建提交的 `ipa-<运行编号>` Release。其他分支手动运行只生成 Actions 构件。截图和日志在 `smoke-screenshots`，IPA 在 `friends-unsigned-ipa`。历史 Release 保留。

## iOS 开发和验证

用 Xcode 16 或以上版本打开 `ios/Friends.xcodeproj`，选择 Friends 和 iPhone 模拟器。真机调试需在 Signing & Capabilities 选择团队，必要时修改 Bundle ID。默认服务地址为 `https://friends.tuqingyu.xyz`，联调时可在 `Models.swift` 的 `ServiceURL` 中替换为测试 Worker 的 HTTPS 地址。

在仓库根目录运行核心回归和模拟器巡访。巡访脚本使用 Node.js 22 以上版本构建博客，再把作品集和产品图片复制到模拟器的临时目录。指定一台已启动的 iPhone 模拟器。

```sh
swiftc ios/Friends/{Models,Regions,PersonProfile}.swift tests/CoreTests.swift -o /tmp/friends-tests
/tmp/friends-tests
xcrun simctl list devices available
export UDID='替换为模拟器 UDID'
xcodebuild -project ios/Friends.xcodeproj -scheme Friends -configuration Debug \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath ios/build
xcrun simctl install "$UDID" ios/build/Build/Products/Debug-iphonesimulator/Friends.app
bash tests/run_simulator_tests.sh "$UDID"
```

Debug 参数 `-autoTest` 验证登录会话、好友履历编辑和分组、个人履历增删改、作品集及图片缓存。`-autoSmoke` 再次启动，检查磁盘缓存，打开作品集和大图并验证切换标签不会重复下载首图。两种模式都使用隔离的 URLProtocol 数据和内存凭据。检查 `smoke/` 中的 10 张截图。Release 不编入测试入口。

### 作品集

在 `blog/portfolio.json` 中按产品的 `name` 选择作品，填写游戏类型 `genre` 和玩法简介 `intro`。立项月份、平台、链接、图标和截图来自 `blog/products.json`。构建时生成独立的 `/blog/portfolio.json`，只包含入选作品和对应的图片指纹。发布到 Worker 后在 App 下拉刷新即可更新。

作品集先显示系统缓存目录中的本地内容。再次进入页面时，自动检查更新的间隔至少一分钟。图片按 SHA-256 指纹复用，目录更新时清理失效文件。系统可能在空间不足时清理缓存。

## 博客与作品集

博客源码和[发文工具](blog/README.md)位于 `blog/`，初始内容来自原博客提交 `d3aefd6`。后续在这个仓库维护文章和产品。新稿放到本地 `blog/drafts/`，发布后提交生成的页面、Markdown、目录和图片。更新文章只需重新部署 Worker。

```sh
python -m pip install -r blog/requirements.txt
python blog/create_post.py --rebuild
npm test
npm run deploy
```

Wrangler 在预览和部署前运行 `scripts/build-blog.mjs`，将公开文件放到 `.wrangler/site/blog/`。博客保留全部已发布文章、按项目归组的手记和浏览器批注。App 只读取作品集和产品图片。

## Worker 开发和部署

使用 Node.js 22 或更高版本。在未跟踪的 `.dev.vars` 中配置测试库的 `DATABASE_URL`。本地测试通过内存 PostgreSQL（PGlite）和模拟的短信服务运行，无需线上凭据，不会发短信。

```sh
npm ci
npm test
npx wrangler deploy --dry-run
npm run dev
```

在首次部署支持工作单位的 Worker 前，对该环境的 PostgreSQL 执行 `scripts/add_friend_workplace.sql`。它仅增加可空的 `friends.workplace` 列，可重复执行。

在联系人详情点“城市”，填写或清空所在城市。城市沿用与 contacts-app 共享的 `people.city`。联系人接口不读取或修改 `people.province`。PATCH 可以单独或一起提交 `city`、`workplace`，空字符串清空对应字段，省略则保留原值。修改城市不会改变认识地点分组。

首次部署生日和多号码功能前执行 `scripts/shared_person_profile.sql`，与家庭联系人 `003_shared_person_profile.sql` 是同一份迁移。两个服务按相同的 `people.id` 共用姓名、电话号码数组、生日、城市、头像、描述和备注。首次建列时导入原号码和家庭联系人的出生年份。再次执行不会覆盖后续修改或恢复已经清空的字段。

- 在联系人详情点“生日”或“电话”即可编辑。生日按公历记录，支持仅年份、仅月日或完整日期。详情接口返回 `birthday`，PATCH 接受 `YYYY`、`MM-DD` 或 `YYYY-MM-DD`，空字符串清除生日。
- 在编辑页点“添加号码”可逐条添加，点减号可移除，保存后生效。列表和详情返回 `phones` 字符串数组。PATCH 提交完整的 `phones` 数组，空数组清空所有号码，省略则保持原值。列表显示首个号码，所有号码均可搜索。

`scripts/create_resume_table.mjs` 从环境变量读取 `DATABASE_URL`，默认只检查表结构，传入 `--apply` 才会建表或迁移。旧表迁移会删除 `period` 和 `sort_order`，执行前先备份并核对日期。

`Check Worker` 工作流只测试和预检。首次发布时用 `npx wrangler secret put` 设置 `DATABASE_URL`，确认同一 Cloudflare 账号下的 `aigf-bridge` 已启用机主短信认证并导出 `OwnerLogin`，核对共享表结构后用 `npm run deploy` 部署。IPA 发布不会修改线上 Worker 或数据库。

## API 约定

`POST /auth/send` 接收 `{"phone":"+86…"}`，`POST /auth/verify` 另收字符串 `code`，校验成功后返回 `token`。私有 `/api/` 请求使用 `Authorization: Bearer <token>`。App 不提供手动登出入口。会话令牌仅保存在本机钥匙串中，最长期限为 180 天。私有接口返回 401 时，App 清除失效会话及私有页面数据，提示重新登录。仅在登录时钥匙串保存失败的情况下，App 才会调用 `POST /auth/logout` 撤销未能保存的新令牌。

`OWNER_LOGIN` 是跨 Worker 的 Durable Object 绑定。机主号码和阿里云凭据由知序管理，朋友使用独立实例 `friends-app:owner:v1` 保存发送限额、验证码挑战和会话摘要。更换机主时同步更换实例名以作废旧会话。绑定不可用时私有请求返回 503。不要把机主号码、短信密钥或真实令牌放入源码、构建参数或测试。

| 路径 | 方法 | 说明 |
| --- | --- | --- |
| `/api/friends` | GET | 返回 id、姓名、电话、头像、添加时间、认识地点、当前工作单位和城市，App 可按分组、单位、城市、姓名或电话搜索 |
| `/api/friends/:id` | GET、PATCH、DELETE | 详情含城市、描述、备注、认识地点和当前工作单位。修改仅限好友，删除只解除好友关系，保留共享的 people 行 |
| `/api/resume` | GET、POST | 个人履历按教育和工作分组，同组按开始日期倒序 |
| `/api/resume/:id` | PUT、DELETE | PUT 提交完整表单，省略结束日期表示至今 |
| `/blog/portfolio.json` | GET | 公开作品集和图片指纹，客户端不发送登录令牌 |
| `/blog/catalog.json`、`/blog/postN.md` | GET | 公开博客目录和正文 |

人物资料与 contacts-app 共用 `people` 表，好友关系通过 `friends.id = people.id` 关联。`friends.resume` 记录认识对方的学校、公司等地点。联系人按该字段分组，忽略首尾空白并将连续空白合并为一个空格。

列表只展示一层组织分组。同城组织相邻。城市先按不同组织数从多到少排列，组织数相同时，联系人总数更多的城市排在前面。同城内按每个组织的联系人数从多到少排列。并列时保留首次出现的顺序。成员仍按添加时间和中文姓名排序，现居城市不影响分组。无法识别城市的组织排在已知城市之后，“未分组”始终在末尾。

App 根据组织名称开头的城市名识别归属。可通过 Worker 密钥 `FRIEND_PLACE_CITIES` 指定例外，例如 `{"海滨大学":"广州"}`。该映射仅由登录后的联系人列表以 `place_cities` 返回，优先于名称识别。真实映射不要提交到仓库。

个人时间线单独存放在 `resume` 表。个人履历支持年、年月或完整日期，结束时间为空表示至今。
