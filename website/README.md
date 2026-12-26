# SeaReader 官网

官网由 Cloudflare Workers Static Assets 提供静态页面。简体中文使用 `/`、`/download/`、`/sync/`、`/account/` 和 `/privacy/`，英文与日文分别使用 `/en/` 和 `/ja/`。账户和同步由 Worker、D1 和私有 R2 提供。需要 Node.js 22.12 或更新版本和 npm。

从仓库根目录启动本地预览。普通预览访问 Wrangler 输出的 `http://127.0.0.1:<端口>`，配置了 WorkOS 的预览访问命令给出的 HTTPS 地址。按 Ctrl+C 退出。

```sh
scripts/with-scratch.sh node website/workflow.mjs preview
```

运行单元测试、Wrangler 本地 HTTP 冒烟和 Cloudflare 部署预检。

```sh
scripts/with-scratch.sh node website/workflow.mjs check
```

Windows 可使用 `python -B scripts/with-scratch.py node website/workflow.mjs preview` 或将最后一个参数换成 `check`。站点和 Wrangler 运行数据由当前临时目录管理，npm 下载缓存可在多次运行间复用。

### 本地 WorkOS 登录

参考 [`.dev.vars.example`](.dev.vars.example) 在 `website/.dev.vars` 中设置 `WORKOS_CLIENT_ID`、`WORKOS_API_KEY` 和 `WORKOS_REDIRECT_URI`。使用 WorkOS 测试环境的凭据，并在该应用的 Redirect URIs 中确认已登记 `https://localhost:8787/auth/callback`。配置文件由 Git 忽略，macOS 和 Linux 可设为仅当前用户可读写（`chmod 600 website/.dev.vars`）。预览将配置复制到本次临时目录并随运行清理。 [WorkOS 应用设置](https://workos.com/docs/authkit/applications)

原生端复用同一个 WorkOS 回调地址，通过系统浏览器登录，再使用应用持有的验证器兑换自己的设备会话。接口见[账号与设备](SYNC-API.md#账号与设备)。

修改回调前先在 WorkOS 左上角确认项目为 **SeaReader**、环境为 **Staging**，再在 Applications 中核对该应用的 Client ID 与本地 `WORKOS_CLIENT_ID` 一致。账号下其他项目的 Users 链接会直接打开各自的环境。应用的 Redirects 管理回调，Authentication → Features 管理自助注册和候补名单。可用 `scripts/with-scratch.sh node website/workflow.mjs check` 在临时数据库验证模拟登录、同步与逐设备退出。该命令不使用本地真实身份，实测回调需另运行 `preview`。

2026-12-11 为 SeaReader 建立独立 WorkOS Staging 项目。两个登记地址为 `https://localhost:8787/auth/callback` 和 `https://seareader-staging.onlinefreetools.org/auth/callback`，后者是默认回调。本地预览使用新项目，托管注册和登录入口均返回 HTTP 200。用保留示例域名的一次性身份实测 WorkOS API 注册、验证邮箱和再次登录，随后确认该测试身份已清理。[WorkOS 测试邮箱文档](https://workos.com/docs/email#testing-with-example-domains)

通过项目专用链接可直接进入 SeaReader Staging 的回调设置。若从 keybox 的 Users 页面进入，先用左上角项目菜单切换到 SeaReader。 [SeaReader Staging 回调设置](https://dashboard.workos.com/environment_01M9H8FQ66PSZZ3A6YQV84B171/applications/app_01M9H8FQEW6N2GWGAP1H1ZRYSS/redirects)

在 WorkOS 控制台先确认当前项目是 **SeaReader / Staging**，再打开 **Applications → SeaReader → Redirects**。**Authentication → Features** 中已启用托管注册，候补名单关闭。网页和四个原生客户端发起的授权均使用应用的同一个 HTTPS 回调。线上内测仍要求已验证邮箱位于 Worker 的内测名单中。[控制台与预览复核](../SeaReader-跨端功能验收.md#workos-seareader-dashboard-preview)

另用全新保留域名邮箱，从原生协议打开 AuthKit 登录页，点击托管页的注册入口并提交密码。用该测试身份的验证事件取得一次性邮箱验证码，在同一浏览器验证后回调到本地 Worker。首次兑换建立设备会话，重新登录得到同一账号和新的设备 ID。测试后删除账号，并确认 WorkOS 查询返回 404。[WorkOS 邮箱验证事件](https://workos.com/docs/events#email-verification-events)

排查移动端登录回调时，同时检查浏览器结果页和原生设备兑换。回调 303 只表示重定向。兑换仍为 202 时，应用可以重开登录页。仅在回环地址、测试密钥的本地预览中，授权码交换失败会输出 `WorkOS exchange failed` 和一个类别。

- `http_状态码` 表示上游返回非成功状态，`network` 表示未取得响应，`timeout` 表示超时。
- `response` 表示响应无法读取或缺少用户，`device_label` 表示设备名称无法解码。
- 此诊断不包含用户、授权码、Cookie、请求地址、响应内容或异常文本。没有该提示不能证明兑换成功，仍要核对设备端 200 和登录状态。

真实 WorkOS 联调曾在浏览器返回后失败。当前 Workers 兼容配置会在 `fetch` 发出前拒绝 `redirect: "error"`。授权码请求现在使用 `redirect: "manual"`，按非 2xx 响应处理重定向，新回归在 workerd 中验证正常交换和拒绝转发 307。

通过本地 HTTPS 预览，用一个 WorkOS Staging 测试账号在四个独立 Chrome 会话完成 AuthKit 登录。分别以 Android、iOS、macOS 和 Windows 测试设备名发起原生协议，验证待授权 202、验证器错误 410、真实回调 303、并发兑换只有一次 200，同一账号获得四个设备 ID。四个设备会话接力同步六语种 TXT 的书目、进度和书签，核对快照、增量、私有原书字节及 SHA-256。未登录请求无法下载，撤销一个设备后其余设备可继续访问。测试账号已删除并确认不存在，临时数据库随预览清理。

桌面和移动 Chrome 的独立回归分别打开 15 个本地页面，通过两份模拟设备会话验证 EPUB 书目、进度、书签、原书 SHA-256、离线重试及撤销。Windows、macOS、iPhone 和 Android 已各用同一个线上 WorkOS 内测账号完成原生登录与阅读同步。[四端线上验收](../SeaReader-跨端功能验收.md#workos-public-all-four-native)

用上述 `preview` 命令启动后，从信任本地开发证书的浏览器打开 `https://localhost:8787/account/`。登录页会跳转至 WorkOS AuthKit，完成登录后返回 SeaReader。使用临时数据库的本地 HTTPS 预览允许已验证的 WorkOS 邮箱。WorkOS 登录使用网站会话，客户端仍可使用文件迁移。

本机安装 Chrome 后，可验证三语页面和登录后的体验。测试在临时 D1 中建立独立的桌面和移动浏览器会话，经过真实的本地同步 Worker 和 R2 接口。覆盖离线重试、账号隔离、设备撤销、原书重新加入和阅读数据清除。真实邮箱的邮件投递留到线上验收。

```sh
scripts/with-scratch.sh node website/test/browser-flow.mjs
```

## 部署线上内测

内测域名为 `seareader-staging.onlinefreetools.org`。在域名所属的 Cloudflare 账号准备名为 `seareader-sync-staging` 的 D1 数据库和私有 R2 存储桶。启用 `notify.onlinefreetools.org` 的 Email Sending，并在 Email Routing 中验证计划收取验证码的内测邮箱。账号任意邮箱注册需要另行选择可发往未验证收件人的邮件配置。

在已获授权的 Wrangler 环境运行以下命令。`CLOUDFLARE_ACCOUNT_ID` 和 `SEAREADER_STAGING_DB_ID` 对应上述资源。用安全的环境变量注入 `SEAREADER_STAGING_AUTH_SECRET` ，使用独立的随机密钥。发布入口会应用 D1 迁移，在本次临时目录写入仅当前用户可读的密钥文件，随后交给 Wrangler 并随运行清理。

```sh
scripts/with-scratch.sh node website/workflow.mjs deploy-staging
```

注册向所有完成身份验证的用户开放。如果管理员已在目标 D1 中应用当前所有迁移，并核对 `d1_migrations` 记录，可在命令末尾追加 `--migrations-applied`。

如需在线上内测开放 WorkOS 登录，在对应的 WorkOS 应用中登记 `https://seareader-staging.onlinefreetools.org/auth/callback`，并在发布时一并注入 `SEAREADER_STAGING_WORKOS_CLIENT_ID` 和 `SEAREADER_STAGING_WORKOS_API_KEY`。WorkOS 登录同样要求邮箱已验证。删除账号仍需邮箱验证码。 [WorkOS 回调设置](https://workos.com/docs/authkit/applications) [Cloudflare Worker 密钥](https://developers.cloudflare.com/workers/configuration/secrets/)

日常更新可以追加 `--reuse-secrets`。发布前会核对内测 Worker 中的认证密钥和已启用的 WorkOS 凭据。首次接入或更新 WorkOS 时，可以在该模式同时注入两个 WorkOS 凭据，已有认证密钥继续使用原值。

2026-12-11 已用上述模式把 WorkOS 接入现有线上内测 Worker。默认部署版本为 `d9dcd102-73fb-4dea-ac44-003818fb1fd7`，可回退的前一版本为 `dd7bdf10-4c48-4229-b75f-cb7ce5cfb591`。原有认证密钥、内测邮箱白名单、D1 与 R2 绑定继续使用。远端迁移 `0001` 至 `0004` 均已核对。线上能力接口返回 WorkOS 可用，三个语言的账户页均返回 HTTP 200。验收范围见[跨端功能验收](../SeaReader-跨端功能验收.md#workos-hosted-staging-deployment)。

2026-12-26 开放注册版本 `352e21cf-a8c6-44ee-ab58-59079555d8f1` 已部署至默认 Staging，回退版本为 `d9dcd102-73fb-4dea-ac44-003818fb1fd7`。认证、同步、网站回归和 Worker dry-run 通过，远端四条迁移已核对。线上能力接口返回注册开启、WorkOS 可用、旧验证码入口关闭，未登录账号查询返回 HTTP 401。旧邮箱名单绑定只为历史版本回退保留，当前版本代码无名单判断。实际安装应用的真实账号授权及双向同步验收需单独留证。

线上验收用两台设备或两个独立浏览器会话登录同一内测账号。A 端导入阅读数据并选择上传原书，B 端应自动出现相同书架、进度和书签，且下载的原书与本地 SHA-256 一致。B 端更新位置后，核对 A 端收到更新。再验证另一个账号的隔离、撤销设备和删除账号。使用合成测试书和指定测试邮箱，及时清除测试账号。

数据库结构由 `migrations/` 管理。发布前保留当前 Worker 版本的可回退路径，发生问题时按相应部署版本回退代码。D1 历史备份可能保留过期前的快照，内测恢复老快照需要先在隔离库核对账号删除记录。 [D1 Time Travel](https://developers.cloudflare.com/d1/reference/time-travel/)

四端接入使用 [在线同步 API v1](SYNC-API.md)。本地云端测试复用 `native/tests/FormatFeed/epub-exchange/` 内的 iOS 与 Android 实际导出，以及 `website/test/sync.test.mjs` 中生成的样本数据。

账号页可预览并导入客户端 v1 数据文件和云书架导出的 JSON。合并会保留已有阅读进度和同 ID 的书签。原书通过独立的上传和下载操作管理。

## 更新下载状态

下载信息统一在 `src/download.mjs` 更新。已有可公开下载的正式包或内测包时，填入版本、系统要求、渠道状态和已验证的 HTTPS 链接。直装文件同时填写格式、大小及 SHA-256。复制新版本信息后运行 `check`，并从无需登录的浏览器验证公开链接。

首页预览复用仓库中的 SeaReader 图标、Windows 暖纸书库和 iPhone 阅读截图。路径集中在 `src/build.mjs`。
