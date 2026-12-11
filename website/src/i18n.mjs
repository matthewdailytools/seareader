export const defaultLocale = "zh-Hans";

export const languages = {
  "zh-Hans": { prefix: "", name: "简体中文" },
  en: { prefix: "/en", name: "English" },
  ja: { prefix: "/ja", name: "日本語" },
};

const routes = {
  home: "/",
  download: "/download/",
  sync: "/sync/",
  account: "/account/",
  privacy: "/privacy/",
  notFound: "/404.html",
};

export function sitePath(locale, page) {
  return `${languages[locale].prefix}${routes[page]}`;
}

export const layoutCopy = {
  "zh-Hans": {
    navigation: { home: "首页", download: "下载", sync: "同步指南", account: "账户" },
    skip: "跳到正文",
    mainNav: "主导航",
    footerNav: "页脚导航",
    privacy: "隐私与数据",
    feedback: "提交公开反馈",
    languages: "选择语言",
    metadata: {
      home: ["SeaReader · 原生电子书阅读器", "用 SeaReader 导入 EPUB、TXT 和 PDF，离线阅读，在本机接着读。"],
      download: ["下载 SeaReader", "查看 Windows、macOS、iOS、iPadOS 和 Android 的 SeaReader 下载状态及系统要求。"],
      sync: ["阅读同步与迁移指南 · SeaReader", "了解 SeaReader 在线同步预览，或通过 JSON 文件把阅读记录迁移到新设备。"],
      account: ["账户 · SeaReader", "登录 SeaReader 并管理在线同步设备。"],
      privacy: ["隐私与数据 · SeaReader", "了解 SeaReader 同步哪些数据，以及如何导出、移除原书或删除账户。"],
      notFound: ["404 · SeaReader", "返回 SeaReader 官网首页。"],
    },
    missingTitle: "找不到这个页面",
    missingDescription: "你可以返回首页或查看可用的下载。",
    backHome: "返回首页",
    viewDownloads: "查看下载",
  },
  en: {
    navigation: { home: "Home", download: "Downloads", sync: "Sync guide", account: "Account" },
    skip: "Skip to content",
    mainNav: "Main navigation",
    footerNav: "Footer navigation",
    privacy: "Privacy and data",
    feedback: "Report a public issue",
    languages: "Choose a language",
    metadata: {
      home: ["SeaReader · Native ebook reader", "Import EPUB, TXT, and PDF into SeaReader. Read offline and pick up where you left off on this device."],
      download: ["Download SeaReader", "Check SeaReader availability and system requirements for Windows, macOS, iOS, iPadOS, and Android."],
      sync: ["Reading sync and transfer guide · SeaReader", "Learn about the SeaReader online sync preview or move your reading data to a new device with a JSON file."],
      account: ["Account · SeaReader", "Sign in to SeaReader and manage your online sync devices."],
      privacy: ["Privacy and data · SeaReader", "See what SeaReader syncs and how to export your data, remove book files, or delete your account."],
      notFound: ["404 · SeaReader", "Return to the SeaReader home page."],
    },
    missingTitle: "Page not found",
    missingDescription: "Return to the home page or see what is available to download.",
    backHome: "Back to home",
    viewDownloads: "View downloads",
  },
  ja: {
    navigation: { home: "ホーム", download: "ダウンロード", sync: "同期ガイド", account: "アカウント" },
    skip: "本文へ移動",
    mainNav: "メインナビゲーション",
    footerNav: "フッターナビゲーション",
    privacy: "プライバシーとデータ",
    feedback: "公開 Issue を報告",
    languages: "言語を選択",
    metadata: {
      home: ["SeaReader · ネイティブ電子書籍リーダー", "EPUB、TXT、PDF を SeaReader に取り込んでオフラインで読み、同じ端末で続きから再開できます。"],
      download: ["SeaReader をダウンロード", "Windows、macOS、iOS、iPadOS、Android 向け SeaReader の配布状況と動作環境を確認できます。"],
      sync: ["読書データの同期と移行 · SeaReader", "オンライン同期のプレビューについて確認し、JSON ファイルで新しい端末に読書データを移す方法を調べられます。"],
      account: ["アカウント · SeaReader", "SeaReader にログインして、オンライン同期に使う端末を管理します。"],
      privacy: ["プライバシーとデータ · SeaReader", "SeaReader が同期するデータと、書き出し、原本の削除、アカウントの削除方法を確認できます。"],
      notFound: ["404 · SeaReader", "SeaReader のホームに戻ります。"],
    },
    missingTitle: "ページが見つかりません",
    missingDescription: "ホームに戻るか、ダウンロードできるバージョンをご確認ください。",
    backHome: "ホームに戻る",
    viewDownloads: "ダウンロードを見る",
  },
};
