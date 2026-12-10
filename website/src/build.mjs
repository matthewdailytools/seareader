import { copyFile, mkdir, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { renderDownloads } from "./download.mjs";
import { renderHome } from "./home.mjs";
import { renderSync } from "./sync.mjs";

const source = dirname(fileURLToPath(import.meta.url));
const repository = join(source, "../..");
const images = {
  "logo.png": "native/ios/Sources/Assets.xcassets/AppIcon.appiconset/SeaReader.png",
  "windows-library.png": "native/design/windows/light/home-wide.png",
  "iphone-reader.png": "native/ios/验收/2026-12-04/iPhone/warm-reader-hidden.png",
};

const navigation = [
  { path: "/", label: "首页" },
  { path: "/download/", label: "下载" },
  { path: "/sync/", label: "同步指南" },
];

const pages = [
  {
    path: "/",
    file: "index.html",
    title: "SeaReader · 原生电子书阅读器",
    description: "用 SeaReader 导入 EPUB、TXT 和 PDF，离线阅读，在本机接着读。",
    render: renderHome,
  },
  {
    path: "/download/",
    file: "download/index.html",
    title: "下载 SeaReader",
    description: "查看 Windows、macOS、iOS、iPadOS 和 Android 的 SeaReader 下载状态及系统要求。",
    render: renderDownloads,
  },
  {
    path: "/sync/",
    file: "sync/index.html",
    title: "阅读数据迁移指南 · SeaReader",
    description: "在 SeaReader 中导出阅读数据，并在新设备导入同一原书和 JSON 文件。",
    render: renderSync,
  },
  {
    file: "404.html",
    title: "404 · SeaReader",
    description: "返回 SeaReader 官网首页。",
    render: () => `<section class="page-intro container">
      <h1>找不到这个页面</h1>
      <p>你可以返回首页或查看可用的下载。</p>
      <div class="actions"><a class="button button-primary" href="/">返回首页</a><a class="button button-secondary" href="/download/">查看下载</a></div>
    </section>`,
  },
];

function renderPage({ path, title, description, render }) {
  const links = navigation.map(({ path: href, label }) =>
    `<a href="${href}"${href === path ? ' aria-current="page"' : ""}>${label}</a>`).join("\n        ");
  return `<!doctype html>
<html lang="zh-Hans">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="description" content="${description}">
  <meta name="theme-color" content="#f6f3e9">
  <title>${title}</title>
  <link rel="icon" type="image/png" href="/assets/logo.png">
  <link rel="stylesheet" href="/assets/site.css">
  ${path === "/" ? '<script type="module" src="/assets/platform.mjs"></script>' : ""}
</head>
<body>
  <a class="skip-link" href="#main">跳到正文</a>
  <header class="site-header">
    <div class="container header-inner">
      <a class="brand" href="/"><img src="/assets/logo.png" alt="" width="38" height="38"><span>SeaReader</span></a>
      <nav class="site-nav" aria-label="主导航">
        ${links}
      </nav>
    </div>
  </header>
  <main id="main" tabindex="-1">
    ${render()}
  </main>
  <footer class="site-footer">
    <div class="container footer-inner">
      <a class="brand" href="/">SeaReader</a>
      <nav aria-label="页脚导航"><a href="/download/">下载</a><a href="/sync/">同步指南</a></nav>
    </div>
  </footer>
</body>
</html>
`;
}

export async function buildSite(output) {
  const assets = join(output, "assets");
  await mkdir(assets, { recursive: true });
  for (const page of pages) {
    const destination = join(output, page.file);
    await mkdir(dirname(destination), { recursive: true });
    await writeFile(destination, renderPage(page));
  }

  await Promise.all([
    copyFile(join(source, "_headers"), join(output, "_headers")),
    copyFile(join(source, "site.css"), join(assets, "site.css")),
    copyFile(join(source, "platform.mjs"), join(assets, "platform.mjs")),
    ...Object.entries(images).map(([name, path]) => copyFile(join(repository, path), join(assets, name))),
  ]);
}
