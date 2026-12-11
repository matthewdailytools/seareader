import { platforms, releaseStatus } from "./download.mjs";
import { defaultLocale, sitePath } from "./i18n.mjs";

const copy = {
  "zh-Hans": {
    title: "为你的电子书准备的原生阅读器",
    description: "导入 EPUB、TXT 和 PDF，按自己的习惯调整排版。离线也能阅读，下次打开就能接着读。",
    downloads: "查看下载",
    sync: "同步指南",
    desktopAlt: "Windows 版 SeaReader 的暖纸书库，展示书封和续读位置",
    phoneAlt: "iPhone 版 SeaReader 的单页阅读界面",
    preview: "原生客户端预览",
    platforms: "选择你的设备",
    transfer: "换设备，带上阅读记录",
    transferDescription: "用阅读数据交换，把可恢复的进度与书签迁移到已导入同一原书的新设备。",
    status: "受邀用户可用支持云同步的内测版，在 Windows、macOS、iOS／iPadOS 和 Android 上同步书架与阅读记录。",
    guide: "查看同步与迁移指南",
  },
  en: {
    title: "A native reader for your ebooks",
    description: "Import EPUB, TXT, and PDF, and set the layout the way you like it. Read offline and pick up where you left off.",
    downloads: "View downloads",
    sync: "Sync guide",
    desktopAlt: "SeaReader for Windows showing book covers and reading progress in the warm paper library",
    phoneAlt: "SeaReader for iPhone showing a single reading page",
    preview: "Native app preview",
    platforms: "Choose your device",
    transfer: "Take your reading data to a new device",
    transferDescription: "Transfer supported reading positions and bookmarks to a device with the same book files.",
    status: "Invited testers can sync their library and reading data on Windows, macOS, iOS, iPadOS, and Android with a beta build that supports cloud sync.",
    guide: "Read the sync and transfer guide",
  },
  ja: {
    title: "手持ちの本を読む電子書籍リーダー",
    description: "EPUB、TXT、PDF を取り込み、読みやすいようにレイアウトを調整できます。オフラインで読めて、次に開いたときは続きから再開できます。",
    downloads: "ダウンロードを見る",
    sync: "同期ガイド",
    desktopAlt: "表紙と読書の進み具合が並ぶ Windows 版 SeaReader の本棚",
    phoneAlt: "iPhone 版 SeaReader の単ページ表示",
    preview: "ネイティブアプリのプレビュー",
    platforms: "お使いの端末を選ぶ",
    transfer: "新しい端末に読書データを移す",
    transferDescription: "同じ電子書籍を取り込んだ端末に、対応する読書位置としおりを移せます。",
    status: "招待を受けた方は、クラウド同期対応のベータ版で、Windows、macOS、iOS、iPadOS、Android 間の本棚と読書データを同期できます。",
    guide: "同期と移行のガイドを見る",
  },
};

export function renderHome(locale = defaultLocale) {
  const labels = copy[locale];
  const downloadPath = sitePath(locale, "download");
  const syncPath = sitePath(locale, "sync");
  return `<section class="hero container" aria-labelledby="home-title">
    <div class="hero-copy">
      <h1 id="home-title">${labels.title}</h1>
      <p class="hero-description">${labels.description}</p>
      <div class="actions">
        <a class="button button-primary" href="${downloadPath}" data-download-link>${labels.downloads}</a>
        <a class="button button-secondary" href="${syncPath}">${labels.sync}</a>
      </div>
    </div>
    <figure class="product-preview">
      <div class="device-stage">
        <div class="desktop-frame">
          <img src="/assets/windows-library.png" width="1267" height="780" fetchpriority="high" alt="${labels.desktopAlt}">
        </div>
        <div class="phone-frame">
          <img src="/assets/iphone-reader.png" width="1206" height="2622" alt="${labels.phoneAlt}">
        </div>
      </div>
      <figcaption>${labels.preview}</figcaption>
    </figure>
  </section>
  <section class="home-platforms" aria-labelledby="home-platforms-title">
    <div class="container home-platforms-inner">
      <h2 id="home-platforms-title">${labels.platforms}</h2>
      <ul class="home-platform-links">
        ${platforms.map((platform) => `<li><a href="${downloadPath}#${platform.id}">
          <span>${platform.name}</span>
          <span class="home-platform-status">${releaseStatus(platform, locale)}</span>
        </a></li>`).join("\n        ")}
      </ul>
    </div>
  </section>
  <section class="section container" aria-labelledby="home-transfer-title">
    <div class="transfer-panel">
      <div>
        <h2 id="home-transfer-title">${labels.transfer}</h2>
        <p>${labels.transferDescription}</p>
        <p class="sync-status">${labels.status}</p>
      </div>
      <a class="button button-secondary" href="${syncPath}">${labels.guide}</a>
    </div>
  </section>`;
}
