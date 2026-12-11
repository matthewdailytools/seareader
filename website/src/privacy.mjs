import { layoutCopy, sitePath } from "./i18n.mjs";

const copy = {
  "zh-Hans": {
    overview: "在线同步以 SeaReader 账户为单位。你可以在账户页查看并管理云端数据。",
    sections: [
      ["账户与设备", "SeaReader 可以向你的邮箱发送登录验证码。选择通过 WorkOS 登录时，SeaReader 会用 WorkOS 返回的用户 ID 和已验证邮箱关联账户。登录后，浏览器保存会话 Cookie，账户页会列出设备名称和最近活跃时间。你可以撤销其他设备的访问权限。"],
      ["书架和阅读记录", "云书架保存书名、作者、文件哈希、阅读位置和书签。导入 JSON 时，浏览器先提供预览，确认后才同步选中的书目和受支持的记录。在线同步由 Cloudflare 提供。"],
      ["原书文件", "选择上传原书后，文件会存入私有云端存储。同一账户的已登录设备可以下载该文件。你可以单独移除云端原书并保留书架记录。"],
      ["导出与删除", "账户页可将云端阅读记录导出为 JSON，原书需要逐本下载。删除账户前需重新验证邮箱。删除后会话立即失效，云端文件随后在后台清理。已下载的文件和设备里的本地书库由你自行管理。"],
    ],
    account: "管理账户与数据",
  },
  en: {
    overview: "Online sync uses your SeaReader account. Review and manage your cloud data from the account page.",
    sections: [
      ["Account and devices", "SeaReader can send a sign-in code to your email address. If you choose to sign in with WorkOS, SeaReader associates your account with the user ID and verified email address it receives from WorkOS. After sign-in, the browser stores a session cookie. The account page lists device names and recent activity. You can revoke access from other devices."],
      ["Library and reading records", "The cloud library stores titles, authors, file hashes, reading positions, and bookmarks. The browser previews a JSON import before you confirm which books and supported records to sync. Cloudflare provides the infrastructure for online sync."],
      ["Original book files", "When you choose to upload an original, SeaReader stores the file in private cloud storage. Devices signed in to the same account can download it. You can remove the uploaded file and keep its library records."],
      ["Export and deletion", "The account page exports cloud reading records as JSON. Download original files separately. Account deletion requires fresh email verification. Sessions end immediately and cloud files are removed in the background. You manage your downloads and local libraries on your own devices."],
    ],
    account: "Manage your account and data",
  },
  ja: {
    overview: "オンライン同期は SeaReader アカウント単位で行われます。アカウントページでクラウド上のデータを確認し、管理できます。",
    sections: [
      ["アカウントと端末", "SeaReader はメールでログイン用の確認コードを送信できます。WorkOS でログインする場合、SeaReader は WorkOS から受け取ったユーザー ID と確認済みのメールアドレスをアカウントに関連付けます。ログイン後、ブラウザーはセッション Cookie を保存します。アカウントページでは端末名と最終利用時刻を確認し、ほかの端末のアクセスを取り消せます。"],
      ["本棚と読書記録", "クラウド本棚には書名、著者、ファイルのハッシュ値、読書位置、しおりが保存されます。JSON の読み込みではブラウザーにプレビューが表示され、確認後に選んだ本と対応する記録が同期されます。オンライン同期の基盤には Cloudflare を使用しています。"],
      ["電子書籍の原本", "アップロードを選んだ原本は非公開のクラウドストレージに保存されます。同じアカウントでログインした端末からダウンロードできます。本棚の記録を残し、原本だけを削除することもできます。"],
      ["書き出しと削除", "アカウントページからクラウドの読書記録を JSON で書き出せます。電子書籍の原本は個別にダウンロードしてください。アカウントの削除にはメールでの再認証が必要です。削除するとセッションはすぐに無効になり、クラウドのファイルはバックグラウンドで消去されます。ダウンロード済みのファイルや端末内の本棚は、ご自身で管理してください。"],
    ],
    account: "アカウントとデータを管理する",
  },
};

export function renderPrivacy(locale) {
  const { overview, sections, account } = copy[locale];
  return `<section class="page-intro container">
    <h1>${layoutCopy[locale].privacy}</h1>
    <p>${overview}</p>
    <div class="actions"><a class="button button-secondary" href="${sitePath(locale, "account")}">${account}</a></div>
  </section>
  <div class="container">
    ${sections.map(([title, description]) => `<section class="section-heading section">
      <h2>${title}</h2>
      <p>${description}</p>
    </section>`).join("\n    ")}
  </div>`;
}
