# SeaReader 在线同步 API v1

Web 客户端和原生客户端从 `/api/v1/` 发起请求，使用 `Secure`、`HttpOnly` 的设备会话 Cookie。写请求使用匹配的 `Origin`，JSON 提交使用 `application/json`。同步业务只读取认证后得到的账号和设备。

浏览器加载 `/me` 后，在账户相关请求中发送 `X-SeaReader-Device`，值为当前界面的 `deviceId`。当同一浏览器中的其他标签页更换账号，服务端会对旧界面的请求返回 `409 session_changed`。客户端应清除旧界面和待重试的操作，再用 `/me` 读取当前会话。

## 账号与设备

| 接口 | 请求或结果 |
| --- | --- |
| `GET /auth/availability` | 返回 `registrationOpen`。启用 WorkOS 时返回 `workosAvailable:true` 和 `emailCodeAvailable:false`。 |
| `POST /auth/start` | 旧邮件登录 `{email, locale}`。仅在未启用 WorkOS 的环境发放原验证码。受理返回 `202 {ok:true}`。 |
| `POST /auth/verify` | 旧邮件登录 `{email, code, deviceName}`。启用 WorkOS 时，旧邮件登录接口统一返回 `403 workos_required`。 |
| `POST /auth/workos/start` | `{locale, deviceName}` 开始 AuthKit 登录，返回 `{url}`。浏览器访问该地址后由 WorkOS 回调站点根路径下的 `/auth/callback`。成功后建立 SeaReader 设备会话并返回账号页。 |
| `POST /auth/native/start` | `{locale, deviceName, codeChallenge}` 开始原生端 WorkOS 注册或登录，返回 `{flowId, browserUrl, expiresIn}`，有效期的单位为秒。原生端使用系统浏览器打开同源 `browserUrl`。 |
| `POST /auth/native/redeem` | `{flowId, codeVerifier}`。授权进行中返回 `202 {status:"pending"}`。成功兑换一次设备会话，返回 `200 {account:{id,email},device:{id,name},reauthAt:null}` 和 `Set-Cookie`。过期、取消、验证失败或已兑换返回 `410 native_flow_expired`。 |
| `GET /me` | `{accountId, deviceId, email, reauthAt}`。时间使用 Unix 毫秒。 |
| `GET /devices` | 当前账号的设备会话。每行包含 `id`、`name`、登录时间 `createdAt`、最近活动时间 `lastSeenAt` 和本机标记 `isCurrent`。 |
| `DELETE /devices/{id}` | 撤销对应设备的会话。 |
| `POST /auth/logout` | 结束当前设备会话。 |
| `POST /auth/reauth/start`、`POST /auth/reauth/verify` | 分别提交 `{locale}`、`{code}`，为当前设备完成删除前的身份验证。 |
| `GET /account/export` | `seareader.cloud.export` 版本 1 的记录快照。 |
| `DELETE /account` | 需要五分钟内完成二次验证。清除会话并立即阻断云端访问，后台清理私有原书。 |

原生端为每次请求生成 32 个随机字节，使用无填充的 Base64URL 表示作为 `codeVerifier`。`codeChallenge` 是该字符串的 UTF-8 字节做 SHA-256 后的无填充 Base64URL。验证器留在发起登录的应用内存中。WorkOS 浏览器继续使用现有 `/auth/callback`，页面提示完成后返回应用。应用可以在前台按间隔轮询兑换，取消或过期时丢弃验证器。只接受与 API 同一 HTTPS 源的 `/auth/native?flow=…` 地址，并使用系统凭据存储保存兑换得到的会话。

原生登录回调重定向到 `/auth/native/result`。授权码交换未完成且当前浏览器尝试仍匹配有效的待授权请求时，回调使用 `status=retry`。仅在应用仍等待时重开登录网页。取消、身份被拒、过期、已完成或被新尝试取代的回调不会给出重开提示。结果页仅按语言和状态展示固定文案，不带流程或设备标识。刷新旧标签页不会查询当前账号，应用始终根据兑换结果判断是否登录。

iOS 与 Android 在已登录设备页为本机和同名设备显示会话编号。对设备记录的 `id` 原样按 UTF-8 取 SHA-256，取前 6 字节，以大写十六进制每四位一组，用短横线连接。用户可以在对应设备上核对这个编号，重新登录后编号随会话变化。编号仅用于显示，不参与鉴权或目标查找。撤销请求须使用所选行的完整 `id`。

## 同步快照与增量

1. `GET /sync/snapshot` 返回 `{books, progress, bookmarks, conflicts, cursor}`，记录和游标来自同一个数据库事务。切换账号时重建各集合和游标。
2. `GET /sync/pull?cursor=N` 按账号返回最多 100 条变更。响应 `{changes, cursor, hasMore}`。变更项包含 `{kind,id,entity}`，`entity:null` 表示删除。收到 `book` 删除时，同时移除该书的进度、书签和冲突候选。`hasMore` 为真时继续拉取，按服务器游标续接。
3. `POST /sync/push` 接受 `{operations:[{opId,type,id,baseRev,value}]}`。最多 20 个操作和 64 KiB JSON。依提交顺序逐项处理并返回 `applied`、`unchanged`、`conflict` 或 `rejected`。同一 `opId` 重试复用结果，更新内容应使用新的 `opId`。`retry_later` 可以复用原请求重试。

| 操作 | 对象及字段 |
| --- | --- |
| `book.upsert` | `id` 是 `format:sha256`。`value` 含 `format`、`sha256`、`title` 和可选 `author`。响应的 `hasOriginal` 由服务端管理。 |
| `book.delete` | `id` 为书目 ID，传当前 `baseRev`。删除云书目及所属记录。 |
| `book.restore` | 用户确认后重新加入一本已删除的书。`value` 与 `book.upsert` 一致。`baseRev` 使用 `record_deleted` 返回的已删除版本，并提交新的 `opId`。 |
| `progress.set` | `id` 为书目 ID。`value` 含 `bookId`、`anchor` 和可选 `percent`。过期版本的不同位置成为冲突候选。 |
| `progress.resolve` | `value` 含 `candidateId`，值为 `null` 时保留云端进度。传入用户看到的进度版本 `baseRev` 及该书的候选总数 `value.candidateCount`。有新候选时返回 `conflict / candidates_changed`，刷新后请用户重新选择。兼容未发送候选总数的旧客户端。 |
| `bookmark.upsert` | `id` 为稳定书签 ID。`value` 含 `bookId`、`anchor`、`label`。同一书签的版本冲突返回现有记录。 |
| `bookmark.delete` | 传书签 ID 和当前 `baseRev`。 |

进度响应中的可选字段 `lastReadingDevice` 与 `lastReadingAt` 分别表示服务端鉴权设备的名称、最近一次实际接受位置更新的 Unix 毫秒时间。客户端不能指定这两个字段。相同位置与百分比的重试保持原版本、设备和时间；选择冲突候选后保留所选候选的设备和创建时间，保留当前进度时保留当前来源。历史记录允许两字段缺失，客户端应显示未知来源，并保留既有排序。客户端不需要回传这两个字段，旧版可忽略。服务器接收时间可能晚于离线阅读发生时间。

`baseRev:0` 用于首次记录，写入结果提供新版本。书目和书签的删除保留服务端标记，阻止旧设备恢复已移除的云记录。导入 Windows v1 JSON 时，整数书签 ID 只属于该导出文件。客户端以规范化的书目及位置计算稳定书签 ID，已有云进度继续保留。

iOS 和 Android 在上次同步已确认某位置的书签删除、本机和云端都已无此书签后，允许在原位置重新添加。两端从该位置的稳定 ID 开始，遇到上次同步已知的删除记录时，把 `bookmark.next:` 和该 ID 拼接后按 UTF-8 求 SHA-256，取前 32 个小写十六进制字符作为下一条记录的 ID。连续删除并重加时重复这一步。两个设备若已同步相同的删除历史，重加时使用相同 ID，名称不同会返回版本冲突。本轮刚收到的删除、未决冲突与旧请求重试仍按原 ID 处理。

重新加入的书从空白阅读记录开始。服务端在书目中返回 `restoredAtRev`。更新该书的进度或书签时，在操作对象中传入相同的 `restoredAtRev`。旧界面提交的操作会收到 `book_replaced`，应先刷新书目和阅读记录。

- TXT 锚点为 `{type:"txt",offset,encoding}`，`offset` 是使用指定编码解码后的 UTF-16 原文偏移。
- EPUB 锚点为 `{type:"epub",chapter,offset,context?}`，`chapter` 是交换契约内从零起算的章序，`offset` 是对应原文的 UTF-16 偏移，`context` 是选填的定位引文。
- PDF 锚点为 `{type:"pdf",page}`，物理页从 1 起算。

旧版无法转换的位置应在导入报告标出。现有格式和样本来自 [Windows v1 交换契约](../SeaReader-跨端功能验收.md#数据交换契约) 和 `native/tests/FormatFeed/epub-exchange/`。


### 阅读位置冲突历史

支持历史归档的客户端首先访问 `GET /api/v1/sync/conflict-history?bookId=<书目ID>`。成功响应包含 `entries`、`cursor` 和 `hasMore`，以 `after=<cursor>` 继续读取，最多每页 100 条。旧服务返回不支持时继续保留待处理候选。

`progress.archive` 使用当前进度 `baseRev`、`value.candidateId: null` 和完整 `value.candidateCount`，将已接受位置及全部候选在一个数据库事务中持久归档并清除待处理记录。保留已接受位置的来源设备及时间。新增候选时返回 `candidates_changed`，客户端拉取更新后重试。已有 `progress.resolve` 同样保存归档历史，旧客户端仍可使用原有协议。

进度历史条目按操作 ID 去重，含 `id`、`kind: "progress"`、`accepted`、`candidates`、`selectedCandidateId` 和 `archivedAt`。恢复某个历史位置时，客户端以当前进度修订和当前书目恢复世代发起新的 `progress.set`，历史记录继续保留。账号导出包含 `conflictHistory`，删除云书或账号时清理对应历史。该接口仅返回当前鉴权账号的数据。


书签版本冲突通过相同历史接口读取，条目含 `kind: "bookmark"`、`accepted`、`incoming` 与 `archivedAt`。晚到的改名遇到已删除记录时保留删除版本，`accepted.deleted` 为 true，旧 ID 仍返回 `record_deleted`。`incoming` 保留原书签 ID、基础版本、动作、位置和名称及来源设备。晚到的删除遇到已接受的新名称时保留当前记录并返回 `stale_revision`。恢复历史书签须使用新的 ID 和 `bookmark.upsert`，客户端继续保护本机私有笔记。

## 私有原书

`PUT /books/{id}/original` 接受主动选择的原书字节。标明 `Content-Length`，服务端核对单文件 25 MiB、账号 250 MiB 的内测配额及书目的 SHA-256。文件准备完成后通过书目增量通知其他在线设备。`GET` 从同一路径下载授权文件，响应通过 `X-Content-SHA256` 提供原书哈希。`DELETE` 移除原书而保留云书目和阅读记录。

上传返回 HTTP 409 时按 `error` 区分原因。`quota_exceeded` 表示账号剩余空间不足，正在上传的文件也计入占用。释放足够空间后可以再次确认上传。`upload_in_progress` 表示同一本原书正在处理，稍后刷新书架核对结果。`book_replaced` 或 `upload_cancelled` 需要重新核对书目。失败后保留本机副本及待同步的阅读记录。

移动端使用 `DELETE /books/{id}/original/revisions/{rev}`，其中 `rev` 为确认时的书目版本。版本变化或原书已移除时返回 409。成功响应内的 `book` 保留书目，`hasOriginal` 为 false。旧服务器不识别此路径，客户端不得回退到无版本的删除接口。

API 失败响应采用 `{error}`，批量操作内的失败使用各项的 `code`。客户端对 `401 unauthenticated` 清除会话，网络异常保留待确认的操作 ID。上线和测试日志使用错误码与耗时，文件名、验证码和正文仅在用户的操作上下文处理。
