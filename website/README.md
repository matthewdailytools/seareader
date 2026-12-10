# SeaReader 官网

官网由 Cloudflare Workers Static Assets 提供静态页面。路由为 `/`、`/download/` 和 `/sync/`。需要 Node.js 22.12 或更新版本和 npm。

从仓库根目录启动本地预览。访问 Wrangler 输出的 `http://127.0.0.1:<端口>`，按 Ctrl+C 退出。

```sh
scripts/with-scratch.sh node website/workflow.mjs preview
```

运行单元测试、Wrangler 本地 HTTP 冒烟和 Cloudflare 部署预检。

```sh
scripts/with-scratch.sh node website/workflow.mjs check
```

Windows 可使用 `python -B scripts/with-scratch.py node website/workflow.mjs preview` 或将最后一个参数换成 `check`。站点和 Wrangler 运行数据由当前临时目录管理，npm 下载缓存可在多次运行间复用。

## 更新下载状态

下载信息统一在 `src/download.mjs` 更新。已有可公开下载的正式包或内测包时，填入版本、系统要求、渠道状态和已验证的 HTTPS 链接。直装文件同时填写格式、大小及 SHA-256。复制新版本信息后运行 `check`，并从无需登录的浏览器验证公开链接。

首页预览复用仓库中的 SeaReader 图标、Windows 暖纸书库和 iPhone 阅读截图。路径集中在 `src/build.mjs`。
