import { defaultLocale, sitePath } from "./i18n.mjs";

const copy = {
  "zh-Hans": {
    title: "跨设备同步与阅读数据迁移",
    overview: "换设备时，可以把原书和阅读数据带到新设备，接着上次的位置读。",
    cloudTitle: "云同步内测",
    cloudDescription: "受邀用户可在 Windows、macOS、iOS／iPadOS 和 Android 上使用支持云同步的内测版。用同一个 WorkOS 账户登录应用，即可同步书目、阅读进度和书签。",
    cloudStatus: "也可在浏览器的账户页查看云书架，导入阅读记录，上传或下载 EPUB、TXT、PDF 原书。",
    account: "查看账户与云书架",
    viewPreview: "了解云同步内测",
    viewSteps: "查看迁移步骤",
    stepsTitle: "三步迁移阅读数据",
    stepsDescription: "请在两台设备上使用支持阅读数据交换的 SeaReader 版本。",
    steps: [
      ["在原设备导出阅读数据", "从 SeaReader 的设置导出 <code>.json</code> 文件，把它和同一份 EPUB、TXT 或 PDF 原书传到新设备。"],
      ["在新设备导入原书", "先把电子书导入 SeaReader 书库。应用按原文件内容匹配，同一份文件改名后仍可匹配。"],
      ["核对并合并阅读数据", "在新设备选择导出的 JSON 文件，核对预览中的匹配书目，再确认恢复或合并。回到书库打开原书，检查续读位置和书签。"],
    ],
    platformsTitle: "各平台的设置入口",
    platforms: [
      ["Windows", "在书库打开「设置」，选择「导出阅读数据」或「恢复阅读数据」。"],
      ["macOS", "打开「SeaReader → 设置 → 数据」，选择「导出跨端阅读数据…」或「恢复跨端阅读数据…」。核对按钮上的「跨端」字样。"],
      ["iOS／iPadOS", "打开「设置 → 阅读数据交换」，选择「导出阅读数据」或「导入阅读数据」。核对后点「合并到本机」。", "也可以从系统分享面板选择 SeaReader，再回到「阅读数据交换」，在「已共享的阅读数据」打开文件。"],
      ["Android", "打开「设置 → 阅读数据交换」，选择「导出阅读数据」或「导入阅读数据」。核对后点「合并到本机」。"],
    ],
    faqTitle: "常见问题",
    questions: [
      ["为什么显示缺少原书？", "JSON 文件只包含阅读数据。请导入原设备使用的同一份电子书，再重新合并 JSON。同名的其他版本会被视为不同书目。"],
      ["新设备已经读过这本书，合并会改动进度吗？", "合并会保留新设备已经保存的阅读位置，补充缺少且可定位的记录。"],
      ["高亮和笔记也可以迁移吗？", "可迁移的记录取决于书籍格式、客户端版本和原文能否定位。遇到无法定位的提示时，可以回到原设备查看原有记录。"],
      ["导出的文件里有哪些私人信息？", "文件可能包含书目、私人笔记、摘录或 OCR 识别文字。迁移时请用你信任的方式传输，并留意收件人和存放位置。"],
    ],
  },
  en: {
    title: "Sync and transfer your reading data",
    overview: "Move your original books and reading data to a new device to pick up where you left off.",
    cloudTitle: "Cloud sync beta",
    cloudDescription: "Invited testers can use a beta build that supports cloud sync on Windows, macOS, iOS, iPadOS, and Android. Sign in to the apps with the same WorkOS account to sync book entries, reading progress, and bookmarks.",
    cloudStatus: "The account page in your browser also lets you view your cloud library, import reading data, and upload or download EPUB, TXT, and PDF files.",
    account: "View account and cloud library",
    viewPreview: "About the cloud sync beta",
    viewSteps: "See the transfer steps",
    stepsTitle: "Transfer your reading data in three steps",
    stepsDescription: "Use a SeaReader version that supports Reading Data Transfer on both devices.",
    steps: [
      ["Export reading data from the original device", "Export a <code>.json</code> file from SeaReader settings. Send it to the new device along with the original EPUB, TXT, or PDF book files."],
      ["Import the book files on the new device", "Add the books to your SeaReader library first. The app matches their contents, so you can still use a file you have renamed."],
      ["Review and merge your reading data", "Select the exported JSON file on the new device, review the books found in the preview, and confirm the restore or merge. Open the book from your library and check the reading position and bookmarks."],
    ],
    platformsTitle: "Where to find the settings",
    platforms: [
      ["Windows", "Open Settings in the library and choose Export reading data or Restore reading data."],
      ["macOS", "In SeaReader → Settings → Data, choose “Export cross-platform reading data…” or “Restore cross-platform reading data…”."],
      ["iOS / iPadOS", "Open Settings → Reading Data Transfer and choose Export Reading Data or Import Reading Data. Review the preview and tap Merge on This Device.", "You can also select SeaReader in the system share sheet. Then open the file under Shared Reading Data in Reading Data Transfer."],
      ["Android", "Open Settings → Reading Data Transfer and choose Export Reading Data or Import Reading Data. Review the preview and tap Merge on This Device."],
    ],
    faqTitle: "Frequently asked questions",
    questions: [
      ["Why does SeaReader say the original book is missing?", "The JSON file contains reading data only. Import the same book file you used on the original device and try merging the JSON again. Another edition is treated as a different book, even if the title matches."],
      ["Will merging change the position I already have on my new device?", "Merging keeps the position already saved on the new device and adds missing records it can locate."],
      ["Can I transfer highlights and notes?", "That depends on the book format, the app version, and whether SeaReader can locate the original passage. If a record cannot be placed, you can still see it on the original device."],
      ["What private information is in the exported file?", "The file may include book details, personal notes, excerpts, or OCR text. Transfer it using a method you trust, and check where you send and store it."],
    ],
  },
  ja: {
    title: "読書データの同期と移行",
    overview: "元の電子書籍と読書データを移せば、新しい端末でも続きから読めます。",
    cloudTitle: "クラウド同期のベータ版",
    cloudDescription: "招待を受けた方は、Windows、macOS、iOS、iPadOS、Android でクラウド同期対応のベータ版を利用できます。各アプリに同じ WorkOS アカウントでログインすると、本の一覧、読書位置、しおりを同期できます。",
    cloudStatus: "ブラウザーのアカウントページでも、クラウド本棚の閲覧、読書データの取り込み、EPUB、TXT、PDF ファイルのアップロードとダウンロードができます。",
    account: "アカウントとクラウド本棚を見る",
    viewPreview: "クラウド同期のベータ版について",
    viewSteps: "移行の手順を見る",
    stepsTitle: "読書データを移す 3 つの手順",
    stepsDescription: "両方の端末で、読書データの転送に対応する SeaReader をお使いください。",
    steps: [
      ["元の端末で読書データを書き出す", "SeaReader の設定で <code>.json</code> ファイルを書き出し、元の EPUB、TXT、PDF ファイルと一緒に新しい端末へ送ります。"],
      ["新しい端末に電子書籍を取り込む", "先に SeaReader の本棚に電子書籍を追加します。ファイルの内容で照合するため、ファイル名を変更していても同じ内容なら一致します。"],
      ["読書データを確認して統合する", "新しい端末で書き出した JSON ファイルを選び、プレビューで本が一致していることを確認してから復元または統合します。本棚から本を開き、読書位置としおりを確認します。"],
    ],
    platformsTitle: "端末ごとの設定",
    platforms: [
      ["Windows", "本棚で「設定」を開き、「読書データをエクスポート」または「読書データを復元」を選びます。"],
      ["macOS", "「SeaReader → 設定 → データ」を開き、「共通読書データを書き出す…」または「共通読書データを復元…」を選びます。"],
      ["iOS／iPadOS", "「設定 → 読書データの転送」で「読書データを書き出す」または「読書データを読み込む」を選びます。プレビューを確認し、「この端末に統合」をタップします。", "システムの共有メニューで SeaReader を選ぶこともできます。その場合は「読書データの転送」の「共有された読書データ」からファイルを開きます。"],
      ["Android", "「設定 → 読書データの転送」で「読書データを書き出す」または「読書データを読み込む」を選びます。プレビューを確認し、「この端末に統合」をタップします。"],
    ],
    faqTitle: "よくある質問",
    questions: [
      ["元の電子書籍が見つからないと表示されるのはなぜですか？", "JSON ファイルに含まれるのは読書データです。元の端末と同じ電子書籍ファイルを取り込み、再度 JSON ファイルを統合してください。同じ書名でも版が違う場合は別の本として扱われます。"],
      ["新しい端末ですでに読み始めた本の位置は変わりますか？", "統合では新しい端末に保存済みの読書位置を保ち、位置を特定できる不足分の記録を追加します。"],
      ["ハイライトやメモも移せますか？", "移行できる記録は、本の形式、アプリのバージョン、元の箇所を特定できるかどうかで変わります。移行できなかった記録は元の端末で確認できます。"],
      ["書き出したファイルにどんな個人データが含まれますか？", "書誌情報、個人的なメモ、抜粋、OCR で読み取った文字が含まれる場合があります。信頼できる方法で転送し、送信先と保存場所を確認してください。"],
    ],
  },
};

export function renderSync(locale = defaultLocale) {
  const labels = copy[locale];
  return `
    <section class="page-intro" aria-labelledby="sync-title">
      <div class="container">
        <h1 id="sync-title">${labels.title}</h1>
        <p>${labels.overview}</p>
        <div class="actions">
          <a class="button button-primary" href="#steps">${labels.viewSteps}</a>
          <a class="button button-secondary" href="#online-sync">${labels.viewPreview}</a>
        </div>
      </div>
    </section>

    <section class="section" id="steps" aria-labelledby="steps-title" tabindex="-1">
      <div class="container">
        <div class="section-heading">
          <h2 id="steps-title">${labels.stepsTitle}</h2>
          <p>${labels.stepsDescription}</p>
        </div>
        <ol class="guide-steps">
          ${labels.steps.map(([title, description]) => `<li class="guide-step">
            <h3>${title}</h3>
            <p>${description}</p>
          </li>`).join("\n          ")}
        </ol>
      </div>
    </section>

    <section class="section" aria-labelledby="platform-guide-title">
      <div class="container">
        <div class="section-heading">
          <h2 id="platform-guide-title">${labels.platformsTitle}</h2>
        </div>
        <div class="guide-platforms">
          ${labels.platforms.map(([name, ...instructions]) => `<article class="guide-platform">
            <h3>${name}</h3>
            ${instructions.map((instruction) => `<p>${instruction}</p>`).join("\n            ")}
          </article>`).join("\n          ")}
        </div>
      </div>
    </section>

    <section class="section container" id="online-sync" aria-labelledby="online-sync-title" tabindex="-1">
      <div class="transfer-panel">
        <div>
          <h2 id="online-sync-title">${labels.cloudTitle}</h2>
          <p>${labels.cloudDescription}</p>
          <p class="sync-status">${labels.cloudStatus}</p>
        </div>
        <a class="button button-secondary" href="${sitePath(locale, "account")}">${labels.account}</a>
      </div>
    </section>

    <section class="section" aria-labelledby="sync-faq-title">
      <div class="container">
        <div class="section-heading">
          <h2 id="sync-faq-title">${labels.faqTitle}</h2>
        </div>
        <div class="faq-list">
          ${labels.questions.map(([question, answer]) => `<details>
            <summary>${question}</summary>
            <p>${answer}</p>
          </details>`).join("\n          ")}
        </div>
      </div>
    </section>`;
}
