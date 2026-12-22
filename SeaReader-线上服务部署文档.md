# SeaReader 线上服务部署文档

适用范围：Cloudflare Workers + D1 + 私有 R2 + WorkOS Staging 内测服务。

当前项目的线上内测域名：`https://seareader-staging.onlinefreetools.org`

## 1. 服务组成

| 组件 | 用途 |
|---|---|
| Cloudflare Worker | API、认证、同步和原书传输 |
| Static Assets | 官网、账户页和同步页面 |
| D1 | 账号、设备、同步记录、事件和幂等回执 |
| 私有 R2 | 用户上传的私有原书 |
| WorkOS AuthKit | 网页和原生客户端登录授权 |

部署配置位于：

- `website/wrangler.jsonc`
- `website/workflow.mjs`
- `website/migrations/`
- `website/worker/`
- `website/SYNC-API.md`

## 2. 前置准备

需要：

- Node.js `22.12+`
- npm
- 已授权的 Wrangler 环境
- Cloudflare Account ID
- Cloudflare D1 数据库
- Cloudflare 私有 R2 存储桶
- WorkOS Staging 应用及 API 凭据

在 Cloudflare 中准备：

- D1 数据库：`seareader-sync-staging`
- R2 存储桶：`seareader-sync-staging`
- 自定义域名：`seareader-staging.onlinefreetools.org`
- Email Sending/Email Routing（如果启用邮箱验证码）

## 3. WorkOS 配置

在 WorkOS 控制台选择 **SeaReader / Staging** 项目，配置回调地址：

```text
https://seareader-staging.onlinefreetools.org/auth/callback
```

原生客户端使用同一回调地址，通过 `/auth/native/start` 和 `/auth/native/redeem` 完成设备授权。

确认：

- AuthKit 登录已启用；
- 自助注册和候补名单符合当前内测策略；
- Worker 使用的 Client ID 与 WorkOS 应用一致；
- WorkOS API Key 与 Client ID 成对注入；
- 内测邮箱已经验证，并加入 Worker 白名单。

## 4. 部署所需环境变量

不要把密钥写入仓库或提交到 Git。部署脚本从环境变量读取：

```powershell
$env:CLOUDFLARE_ACCOUNT_ID = "<cloudflare-account-id>"
$env:SEAREADER_STAGING_DB_ID = "<d1-database-id>"
$env:SEAREADER_STAGING_AUTH_SECRET = "<random-secret-at-least-32-characters>"
$env:SEAREADER_STAGING_EMAILS = "reader1@example.com,reader2@example.com"
$env:SEAREADER_STAGING_WORKOS_CLIENT_ID = "<workos-client-id>"
$env:SEAREADER_STAGING_WORKOS_API_KEY = "<workos-api-key>"
```

如果暂不开放邮箱账号登录，可将白名单设为空字符串；WorkOS 登录仍应只允许明确授权的内测账号。

## 5. 运行部署前检查

从仓库根目录执行：

```powershell
python -B scripts/with-scratch.py node website/workflow.mjs check
```

该检查应覆盖：

- 服务端单元测试；
- D1 迁移加载；
- 本地 HTTP 冒烟；
- 认证、同步、冲突和原书接口；
- Wrangler 部署 dry-run；
- 临时目录和测试数据清理。

检查失败时先修复失败项，不应直接部署。

## 6. 部署 Staging

首次部署或需要更新密钥时：

```powershell
python -B scripts/with-scratch.py node website/workflow.mjs deploy-staging
```

部署脚本会：

1. 复制 Worker、迁移和静态资源到本轮临时目录；
2. 校验 Cloudflare Account ID 和 D1 ID；
3. 应用 D1 迁移；
4. 写入临时权限受限的密钥文件；
5. 部署 Worker 和 Static Assets；
6. 执行部署 dry-run/配置检查；
7. 退出时清理临时密钥和构建目录。

日常代码更新、复用线上已有密钥：

```powershell
python -B scripts/with-scratch.py node website/workflow.mjs deploy-staging --reuse-secrets
```

如果 D1 已由管理员核对并应用当前全部迁移，可追加：

```powershell
python -B scripts/with-scratch.py node website/workflow.mjs deploy-staging --reuse-secrets --migrations-applied
```

只有在确认远端 `d1_migrations` 已包含当前迁移时才使用该参数。

## 7. 部署后验收

### 基础检查

```powershell
Invoke-WebRequest https://seareader-staging.onlinefreetools.org/
Invoke-WebRequest https://seareader-staging.onlinefreetools.org/account/
Invoke-WebRequest https://seareader-staging.onlinefreetools.org/api/v1/me
```

未登录访问 API 应返回 `401 unauthenticated`，而不是 `500` 或泄露内部错误。

### 最小业务验收

使用临时内测账号和两台设备/两个独立浏览器会话验证：

1. 登录、退出和重新登录；
2. 两台设备显示为不同会话；
3. A 端导入书籍、阅读并添加书签；
4. A 端同步并上传原书；
5. B 端刷新云端书架，下载原书并核对 SHA-256；
6. B 端修改阅读位置，A 端重新同步后看到更新；
7. 制造进度冲突并确认候选；
8. 撤销 B 端设备，确认 B 端失效、A 端仍可用；
9. 验证另一个账号无法读取该账号数据；
10. 删除测试账号，确认会话失效、同步记录删除、原书清理完成。

本地完整检查命令：

```powershell
python -B scripts/with-scratch.py node website/workflow.mjs check
```

真实 WorkOS/线上 Staging 联调需要使用单独的测试账号，并在验收后删除账号和测试原书。

## 8. 发布记录

每次部署都应记录：

| 项目 | 内容 |
|---|---|
| Git 提交 | `<commit>` |
| Worker 部署版本 | `<deployment-id>` |
| D1 迁移版本 | `0001`–`0004` 等 |
| D1 数据库 ID | 不要写入公开文档 |
| R2 存储桶 | `seareader-sync-staging` |
| WorkOS 环境 | `SeaReader / Staging` |
| 验收账号 | 临时账号 ID，不记录密码 |
| 验收结果 | 通过/失败及证据链接 |
| 回退版本 | `<previous-deployment-id>` |

密钥、Cookie、授权码、原书正文和用户邮箱不要写入部署日志或提交记录。

## 9. 回滚

回滚前先确认：

- 当前 Worker 版本和上一版本的数据库迁移兼容；
- 新版本没有写入旧版本无法理解的数据；
- 没有正在进行的原书上传或账号删除清理；
- 已保存当前部署版本和错误证据。

然后使用 Cloudflare/Wrangler 将 Worker 回退到已验证的上一版本。不要直接回滚 D1 迁移；D1 迁移应通过向前兼容的修复迁移处理。回滚后重新验证登录、`/me`、同步快照、原书下载和设备撤销。

## 10. 故障处理

### 登录失败

- 检查 WorkOS 项目是否为 SeaReader/Staging；
- 检查回调 URL 是否完全匹配；
- 检查 Client ID 和 API Key 是否成对；
- 检查邮箱是否已验证并在白名单中；
- 原生端区分回调 `303` 与设备兑换 `200`，仅回调成功不代表登录完成。

### 同步失败

- 先检查 `401`、`409` 和 `503` 的错误码；
- `401`：清除旧会话并重新登录；
- `session_changed`：清除旧页面和待重试操作，重新读取 `/me`；
- `candidates_changed`：刷新云端状态，让用户重新选择冲突候选；
- 网络异常：保留待操作并使用相同 `opId` 重试。

### 原书失败

- `quota_exceeded`：清理不需要的云端原书后重试；
- `upload_in_progress`：等待并刷新云端书架；
- `book_replaced`/`upload_cancelled`：重新核对书目版本和文件哈希；
- 下载后必须核对 `X-Content-SHA256` 与本地文件。

## 11. 当前限制

当前文档对应的是线上内测服务，不等同于公开生产服务。公开发布前还应补齐：

- 结构化日志、指标和告警；
- 登录、兑换、同步和上传限流；
- D1/R2 备份恢复演练；
- 账号删除异步清理的重试和可观测状态；
- 正式签名客户端和实体设备联调；
- 跨版本客户端兼容测试；
- 隐私、数据保留和原书加密说明。

## 12. 相关文档

- [在线同步 API v1](website/SYNC-API.md)
- [网站与部署说明](website/README.md)
- [云同步闭环分析](SeaReader-云同步闭环分析-2026-12-22.md)
- [服务端开发完成度分析](SeaReader-服务端开发完成度分析-2026-12-22.md)
