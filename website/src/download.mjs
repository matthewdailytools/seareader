import { defaultLocale, sitePath } from "./i18n.mjs";

export const platforms = [
  {
    id: "windows",
    name: "Windows",
    release: {
      version: "preview.246",
      size: "173 MiB",
      url: "https://github.com/matthewdailytools/seareader/releases/download/v0.1.0-native-internal.246/SeaReader-Windows11-x64-native-preview.246.zip",
      notesUrl: "https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246",
      sha256: "f0781c84ba6d6be74bc18c34c9f70836d635b12588e494bce9778d349d33a840",
    },
  },
  { id: "macos", name: "macOS" },
  { id: "ios", name: "iOS / iPadOS" },
  { id: "android", name: "Android" },
];

const copy = {
  "zh-Hans": {
    title: "下载 SeaReader",
    jump: "选择平台",
    grid: "各平台下载",
    upcoming: "尚未开放下载",
    preview: "可下载内测版",
    packageFormat: "未签名便携 ZIP",
    action: (platform) => `下载 ${platform} 内测版`,
    notes: "在 GitHub 查看发布说明",
    checksum: "SHA-256 校验值",
    checksumHelp: "在 ZIP 所在的文件夹打开 PowerShell，运行以下命令，然后比对校验值。",
    transfer: "换到新设备",
    transferDescription: "备份原设备上的阅读数据，在新设备导入原书和阅读记录。",
    guide: "查看阅读同步与迁移指南",
    details: {
      windows: ["Windows 11 · x64", "下载并解压 ZIP，再运行 SeaReader.exe。"],
      macos: ["macOS 14 或更新版本", "内测版支持 Apple Silicon 与 Intel Mac。"],
      ios: ["iOS 18 或 iPadOS 18 及以上", "面向 iPhone 和 iPad，适配手机单页与平板双页阅读。"],
      android: ["Android 8.0 或更新版本", "面向 Android 手机和平板，书库与阅读布局随屏幕宽度调整。"],
    },
  },
  en: {
    title: "Download SeaReader",
    jump: "Choose a platform",
    grid: "Downloads by platform",
    upcoming: "Not yet available for download",
    preview: "Preview available",
    packageFormat: "Unsigned portable ZIP",
    action: (platform) => `Download ${platform} preview`,
    notes: "View release notes on GitHub",
    checksum: "SHA-256 checksum",
    checksumHelp: "Open PowerShell in the folder holding the ZIP. Run this command and compare the checksum it returns.",
    transfer: "Moving to a new device",
    transferDescription: "Back up your reading data, then import your book files and reading records on the new device.",
    guide: "Read the sync and transfer guide",
    details: {
      windows: ["Windows 11 · x64", "Download and extract the ZIP, then run SeaReader.exe."],
      macos: ["macOS 14 or later", "The preview build supports Apple Silicon and Intel Macs."],
      ios: ["iOS 18+ or iPadOS 18+", "Single-page reading on iPhone and two-page spreads on iPad."],
      android: ["Android 8.0 or later", "The library and reader adjust to Android phone and tablet screen sizes."],
    },
  },
  ja: {
    title: "SeaReader をダウンロード",
    jump: "プラットフォームを選択",
    grid: "プラットフォーム別ダウンロード",
    upcoming: "配布準備中",
    preview: "プレビュー版を配布中",
    packageFormat: "未署名のポータブル ZIP",
    action: (platform) => `${platform} プレビュー版をダウンロード`,
    notes: "GitHub でリリースノートを見る",
    checksum: "SHA-256 チェックサム",
    checksumHelp: "ZIP を保存したフォルダーで PowerShell を開き、次のコマンドを実行して、表示された値を照合します。",
    transfer: "新しい端末に移行する",
    transferDescription: "元の端末で読書データをバックアップし、新しい端末に電子書籍ファイルと読書データを取り込みます。",
    guide: "読書データの同期と移行ガイドを見る",
    details: {
      windows: ["Windows 11 · x64", "ZIP をダウンロードして展開し、SeaReader.exe を実行します。"],
      macos: ["macOS 14 以降", "プレビュー版は Apple Silicon と Intel の Mac に対応します。"],
      ios: ["iOS 18／iPadOS 18 以降", "iPhone では単ページで、iPad では見開きで読めます。"],
      android: ["Android 8.0 以降", "スマートフォンやタブレットの画面幅に合わせて、本棚と読書画面が変わります。"],
    },
  },
};

export function releaseStatus(platform, locale = defaultLocale) {
  const labels = copy[locale];
  return platform.release ? labels.preview : labels.upcoming;
}

function renderPlatform(platform, locale) {
  const { id, name, release } = platform;
  const labels = copy[locale];
  const [requirement, description] = labels.details[id];
  return `<article class="download-card" id="${id}" aria-labelledby="${id}-title" tabindex="-1">
    <div class="section-heading">
      <h2 id="${id}-title">${name}</h2>
      <span class="release-status${release ? " release-status-available" : ""}">${releaseStatus(platform, locale)}</span>
    </div>
    <p class="download-meta">${requirement}</p>
    <p>${description}</p>
    ${release ? `
      <p class="download-meta">${release.version} · ${labels.packageFormat} · ${release.size}</p>
      <p><a class="button button-primary" href="${release.url}">${labels.action(name)}</a></p>
      <p><a class="text-link" href="${release.notesUrl}">${labels.notes}</a></p>
      <details class="release-checksum">
        <summary>${labels.checksum}</summary>
        <p>${labels.checksumHelp}</p>
        <code>Get-FileHash -Algorithm SHA256 '${new URL(release.url).pathname.split("/").at(-1)}'</code>
        <code>${release.sha256}</code>
      </details>` : ""}
  </article>`;
}

export function renderDownloads(locale = defaultLocale) {
  const labels = copy[locale];
  return `<section class="page-intro container">
    <h1>${labels.title}</h1>
    <nav class="platform-jump" aria-label="${labels.jump}">
      ${platforms.map(({ id, name }) => `<a href="#${id}">${name}</a>`).join("\n      ")}
    </nav>
  </section>
  <section class="section container" aria-label="${labels.grid}">
    <div class="download-grid">
      ${platforms.map((platform) => renderPlatform(platform, locale)).join("\n      ")}
    </div>
  </section>
  <section class="section container" aria-labelledby="download-transfer-title">
    <div class="section-heading">
      <h2 id="download-transfer-title">${labels.transfer}</h2>
      <p>${labels.transferDescription}</p>
    </div>
    <a class="text-link" href="${sitePath(locale, "sync")}">${labels.guide}</a>
  </section>`;
}
