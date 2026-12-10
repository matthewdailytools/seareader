export const platforms = [
  {
    id: "windows",
    name: "Windows",
    requirement: "Windows 11 · x64",
    release: {
      status: "内测版",
      version: "preview.246",
      format: "未签名便携 ZIP",
      size: "173 MiB",
      url: "https://github.com/matthewdailytools/seareader/releases/download/v0.1.0-native-internal.246/SeaReader-Windows11-x64-native-preview.246.zip",
      notesUrl: "https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246",
      sha256: "f0781c84ba6d6be74bc18c34c9f70836d635b12588e494bce9778d349d33a840",
    },
    description: "下载并解压 ZIP，再运行 SeaReader.exe。",
  },
  {
    id: "macos",
    name: "macOS",
    requirement: "macOS 14 或更新版本",
    status: "尚未开放下载",
    description: "内测版支持 Apple Silicon 与 Intel Mac。",
  },
  {
    id: "ios",
    name: "iOS / iPadOS",
    requirement: "iOS 18 或 iPadOS 18 及以上",
    status: "尚未开放下载",
    description: "面向 iPhone 和 iPad，适配手机单页与平板双页阅读。",
  },
  {
    id: "android",
    name: "Android",
    requirement: "Android 8.0 或更新版本",
    status: "尚未开放下载",
    description: "面向 Android 手机和平板，书库与阅读布局随屏幕宽度调整。",
  },
];

function renderPlatform({ id, name, requirement, release, status, description }) {
  return `<article class="download-card" id="${id}" aria-labelledby="${id}-title">
    <div class="section-heading">
      <h2 id="${id}-title">${name}</h2>
      <span class="release-status${release ? " release-status-available" : ""}">${release?.status ?? status}</span>
    </div>
    <p class="download-meta">${requirement}</p>
    <p>${description}</p>
    ${release ? `
      <p class="download-meta">${release.version} · ${release.format} · ${release.size}</p>
      <p><a class="button button-primary" href="${release.url}">下载 ${name} ${release.status}</a></p>
      <p><a class="text-link" href="${release.notesUrl}">查看发布说明</a></p>
      <details class="release-checksum">
        <summary>SHA-256 校验值</summary>
        <code>${release.sha256}</code>
      </details>` : ""}
  </article>`;
}

export function renderDownloads() {
  return `<section class="page-intro container">
    <h1>下载 SeaReader</h1>
    <nav class="platform-jump" aria-label="选择平台">
      ${platforms.map(({ id, name }) => `<a href="#${id}">${name}</a>`).join("\n      ")}
    </nav>
  </section>
  <section class="section container" aria-label="各平台下载">
    <div class="download-grid">
      ${platforms.map(renderPlatform).join("\n      ")}
    </div>
  </section>
  <section class="section container" aria-labelledby="download-transfer-title">
    <div class="section-heading">
      <h2 id="download-transfer-title">换到新设备</h2>
      <p>备份原设备上的阅读数据，在新设备导入原书和阅读记录。</p>
    </div>
    <a class="text-link" href="/sync/">查看阅读数据迁移指南</a>
  </section>`;
}
