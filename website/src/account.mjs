import { defaultLocale, languages, layoutCopy, sitePath } from './i18n.mjs'

const copy = {
  title: ['SeaReader 账号', 'SeaReader account', 'SeaReader アカウント'],
  intro: ['在浏览器中管理云书架、阅读记录和已登录设备。客户端可继续使用文件迁移。', 'Manage your cloud library, reading records and devices in the browser. The apps support file transfers.', 'ブラウザーでクラウド本棚、読書記録、ログイン済みの端末を管理できます。アプリではファイルでデータを移行できます。'],
  needJavaScript: ['请启用 JavaScript 以使用账号和云书架。', 'Enable JavaScript to use your account and cloud library.', 'アカウントとクラウド本棚を使うには JavaScript を有効にしてください。'],
  loading: ['正在读取账号状态…', 'Checking account status…', 'アカウントの状態を確認中…'],
  working: ['正在处理…', 'Working…', '処理中…'],
  signedOut: ['已退出登录。', 'You are signed out.', 'ログアウトしました。'],
  sessionChanged: ['已切换到当前浏览器中的账号。', 'Switched to the account signed in on this browser.', 'このブラウザーでログイン中のアカウントに切り替えました。'],
  authTitle: ['注册或登录', 'Create an account or sign in', 'アカウントを作成・ログイン'],
  authIntro: ['云书架目前面向已获邀请的邮箱。输入邮箱和收到的一次性验证码，首次验证后会创建账号。', 'The cloud library is open to invited email addresses. Enter your address and the one-time code we send you. Your first verification creates an account.', 'クラウド本棚は招待を受けたメールアドレスで利用できます。メールアドレスと届いたワンタイムコードを入力してください。初回の確認でアカウントが作成されます。'],
  registrationClosed: ['账号注册和登录暂未开放。', 'Registration and sign-in are currently closed.', '現在、アカウントの作成とログインの受付を停止しています。'],
  workosSignIn: ['使用 WorkOS 登录', 'Sign in with WorkOS', 'WorkOS でログイン'],
  workosFailed: ['WorkOS 登录未完成，请重试。', 'WorkOS sign-in did not complete. Try again.', 'WorkOS でログインできませんでした。もう一度お試しください。'],
  signedIn: ['已登录。', 'Signed in.', 'ログインしました。'],
  email: ['邮箱地址', 'Email address', 'メールアドレス'],
  code: ['验证码', 'Verification code', '確認コード'],
  sendCode: ['发送验证码', 'Send code', 'コードを送信'],
  codeSent: ['如果邮箱可用，验证码很快就会送达。', 'If this email address is available, a code will arrive shortly.', 'メールアドレスが利用できる場合は、確認コードがまもなく届きます。'],
  codeDelivery: ['你填写的邮箱 {email}', 'Email address entered {email}', '入力したメールアドレス {email}'],
  verify: ['验证并登录', 'Verify and sign in', '確認してログイン'],
  useAnotherEmail: ['更换邮箱', 'Use another email address', '別のメールアドレスを使う'],
  signOut: ['退出登录', 'Sign out', 'ログアウト'],
  libraryTitle: ['云书架', 'Cloud library', 'クラウド本棚'],
  libraryIntro: ['已同步的书目和阅读记录会显示在同一账号的其他浏览器中。', 'Your books and reading records appear in other browsers signed in to the same account.', '同じアカウントでログインしたほかのブラウザーに、本と読書記録が表示されます。'],
  importTitle: ['导入阅读数据', 'Import reading data', '読書データを読み込む'],
  importIntro: ['选择云书架导出的 JSON，或 SeaReader 客户端的 Windows v1 阅读数据文件。确认后才上传选中的书目和记录。', 'Choose a cloud library export or a SeaReader Windows v1 reading data file. Selected books and records upload after you confirm.', 'クラウド本棚の書き出しファイルか、SeaReader の Windows v1 読書データを選択します。確認後、選んだ本と記録がアップロードされます。'],
  importLabel: ['SeaReader 阅读数据 JSON', 'SeaReader reading data JSON', 'SeaReader の読書データ JSON'],
  importSelection: ['选择要导入的书', 'Choose books to import', '読み込む本を選択'],
  importSubmit: ['导入所选书目', 'Import selected books', '選んだ本を読み込む'],
  selectBooks: ['请至少选择一本书。', 'Select at least one book.', '本を少なくとも 1 冊選んでください。'],
  importSummary: ['可导入 {books} 本书，包含 {records} 条记录。跳过 {skipped} 项。', 'Ready to import {books} {bookWord} and {records} {recordWord}. Skipped items {skipped}.', '{books} 冊の本と {records} 件の記録を読み込めます。{skipped} 件は対象外です。'],
  importReading: ['正在读取本机文件…', 'Reading the file on this device…', 'この端末のファイルを読み取り中…'],
  importComplete: ['已处理所选书目。请在云书架核对导入的记录。', 'Selected books processed. Check the imported records in your cloud library.', '選んだ本の処理が完了しました。クラウド本棚で読み込んだ記録を確認できます。'],
  importPartial: ['部分记录未能导入。请检查书架中已有的记录和待处理的续读位置。', 'Some records could not be imported. Check the library for existing records and reading position conflicts.', '一部の記録を読み込めませんでした。本棚で既存の記録と読書位置の競合を確認してください。'],
  importBad: ['请选择有效的云书架导出文件或 SeaReader Windows v1 阅读数据 JSON。', 'Choose a valid cloud library export or SeaReader Windows v1 reading data JSON.', '有効なクラウド本棚の書き出しファイルか、SeaReader Windows v1 の読書データ JSON を選んでください。'],
  importLarge: ['这个阅读数据文件超过预览上限。', 'This reading data file exceeds the preview limit.', '読書データファイルがプレビューの上限を超えています。'],
  refresh: ['刷新书架', 'Refresh library', '本棚を更新'],
  refreshed: ['已更新云书架。', 'Cloud library refreshed.', 'クラウド本棚を更新しました。'],
  lastSync: ['最近刷新 {time}', 'Last refreshed {time}', '最終更新 {time}'],
  offline: ['暂时无法连接。请联网后重试。', 'The service is unavailable. Reconnect and try again.', '接続できません。オンラインに戻ってから再試行してください。'],
  emptyLibrary: ['云书架还没有书。使用上方的导入入口添加阅读数据，或上传一本原书。', 'Your cloud library is empty. Import reading data above or upload a book file.', 'クラウド本棚に本がありません。上の操作で読書データを読み込むか、本をアップロードしてください。'],
  uploads: ['上传原书', 'Upload book file', '本をアップロード'],
  uploadFile: ['选择 EPUB、TXT 或 PDF', 'Choose an EPUB, TXT or PDF file', 'EPUB、TXT、PDF を選択'],
  uploadIntro: ['原书会保存在你的私有云书架，可在其他已登录浏览器下载。', 'Book files are stored in your private cloud library and can be downloaded in other signed-in browsers.', '本は非公開のクラウド本棚に保存され、ログイン済みのほかのブラウザーでダウンロードできます。'],
  uploadBad: ['请选择可用的 EPUB、TXT 或 PDF 原书。', 'Choose a valid EPUB, TXT or PDF book file.', '有効な EPUB、TXT、PDF を選んでください。'],
  fileLarge: ['原书不能超过 25 MiB。', 'Book files can be up to 25 MiB.', '本のファイルは 25 MiB までです。'],
  fileMismatch: ['文件内容与书架记录不匹配，请重新选择原书。', 'The file does not match the library entry. Choose the original book file.', 'ファイルが本棚の記録と一致しません。元の本のファイルを選んでください。'],
  quotaExceeded: ['云书架存储空间已满。请先移除不需要的原书。', 'Your cloud library storage is full. Remove an unneeded book file first.', 'クラウドの保存容量がいっぱいです。不要な本のファイルを先に削除してください。'],
  uploadProgress: ['正在核对文件并上传…', 'Verifying and uploading the file…', 'ファイルを確認してアップロード中…'],
  uploadComplete: ['原书已上传。', 'Book file uploaded.', '本をアップロードしました。'],
  restoreOriginalConfirm: ['这本书此前已从云书架删除。重新加入会从空白的阅读记录开始。要上传原书吗？', 'This book was removed from your cloud library. Add it back with a fresh reading record and upload the file?', 'この本はクラウド本棚から削除されています。読書記録を新しく始めて、本のファイルをアップロードしますか。'],
  uploadCancelled: ['已取消上传。', 'Upload canceled.', 'アップロードを取り消しました。'],
  bookReplaced: ['此书已重新加入云书架。请查看当前记录后再编辑。', 'This book was added back to the library. Review its current record before editing again.', 'この本は本棚に追加され直しました。編集する前に現在の記録を確認してください。'],
  originalPending: ['原书待上传', 'Book file ready to add', '本のファイルを追加できます'],
  downloadOriginal: ['下载原书', 'Download book file', '本をダウンロード'],
  clearOriginal: ['移除原书', 'Remove book file', '本のファイルを削除'],
  clearOriginalConfirm: ['移除云端原书后，书目和阅读记录仍可查看。', 'Remove the cloud copy? The book entry and reading records will remain available.', 'クラウド上のファイルを削除しますか。本棚の項目と読書記録は引き続き表示できます。'],
  removeBook: ['从云书架删除', 'Delete from cloud library', 'クラウド本棚から削除'],
  removeBookConfirm: ['从云书架删除这本书、原书文件和阅读记录？', 'Delete this book, its file and its reading records from your cloud library?', 'この本とファイル、読書記録をクラウド本棚から削除しますか。'],
  noPosition: ['还没有续读位置。', 'No reading position yet.', '続きの位置はまだありません。'],
  position: ['续读位置', 'Reading position', '読書位置'],
  pdfPage: ['第 {page} 页', 'Page {page}', '{page} ページ'],
  txtOffset: ['原文偏移 {offset}', 'Text offset {offset}', '本文の位置 {offset}'],
  epubChapter: ['第 {chapter} 章', 'Chapter {chapter}', '第 {chapter} 章'],
  nativePosition: ['客户端记录的位置', 'Position from the app', 'アプリで記録した位置'],
  chapterInput: ['章节序号', 'Chapter number', '章番号'],
  encodingInput: ['文字编码', 'Text encoding', '文字コード'],
  offsetInput: ['原文 UTF-16 偏移', 'UTF-16 text offset', '本文の UTF-16 オフセット'],
  contextInput: ['该位置的原文摘录', 'Excerpt at this position', 'この位置の本文の抜粋'],
  pageInput: ['PDF 物理页码', 'PDF page number', 'PDF のページ番号'],
  updatePosition: ['更新续读位置', 'Update reading position', '読書位置を更新'],
  saved: ['已保存。', 'Saved.', '保存しました。'],
  conflictTitle: ['两台设备记录了不同的位置', 'Two devices reported different positions', '端末によって読書位置が異なります'],
  progressConflict: ['已保留这个续读位置。请在书目中选择继续阅读的位置。', 'This position was saved for you to review. Choose a reading position in the book entry.', 'この読書位置を候補として保存しました。本棚の項目で続きの位置を選んでください。'],
  usePosition: ['从这个位置继续', 'Use this position', 'この位置を使う'],
  chosenPosition: ['已更新共同续读位置。', 'Shared reading position updated.', '共有する読書位置を更新しました。'],
  currentPosition: ['当前记录', 'Current position', '現在の位置'],
  bookmarks: ['书签', 'Bookmarks', 'しおり'],
  noBookmarks: ['这本书还没有书签。', 'There are no bookmarks for this book.', 'この本にしおりはありません。'],
  addBookmark: ['为当前位置添加书签', 'Bookmark current position', '現在の位置にしおりを付ける'],
  bookmarkNote: ['书签笔记', 'Bookmark note', 'しおりのメモ'],
  bookmarkConflict: ['另一台设备已保存「{note}」。你的输入仍保留。再次保存即可采用你的编辑。', 'Another device saved “{note}”. Your draft is still here. Save again to keep your edit.', 'ほかの端末が「{note}」を保存しました。入力内容はここに残っています。自分の編集内容を使うには、もう一度保存してください。'],
  emptyBookmarkNote: ['空白笔记', 'blank note', '空のメモ'],
  editBookmark: ['保存书签', 'Save bookmark', 'しおりを保存'],
  deleteBookmark: ['删除书签', 'Delete bookmark', 'しおりを削除'],
  accountData: ['设备与账号数据', 'Devices and account data', '端末とアカウントデータ'],
  devices: ['已登录设备', 'Signed-in devices', 'ログイン済みの端末'],
  thisDevice: ['当前设备', 'This device', 'この端末'],
  genericDevice: ['浏览器', 'Browser', 'ブラウザー'],
  revokeDevice: ['撤销登录', 'Revoke access', 'アクセスを取り消す'],
  revokeConfirm: ['撤销后，这台设备需要重新登录。', 'This device will need to sign in again.', 'この端末で再度ログインが必要になります。'],
  revoked: ['已撤销设备登录。', 'Device access revoked.', '端末のアクセスを取り消しました。'],
  export: ['导出云端阅读数据', 'Export cloud reading data', 'クラウドの読書データを書き出す'],
  exportDescription: ['可用「导入阅读数据」合并此 JSON 中的书目、续读位置和书签。原书可从各书目单独下载。', 'Use Import reading data to merge book entries, reading positions and bookmarks from this JSON file. Download book files from their library entries.', '「読書データを読み込む」で、この JSON の本棚の項目、読書位置、しおりを取り込めます。本のファイルは各項目からダウンロードできます。'],
  exported: ['已开始下载阅读数据。', 'Your reading data download has started.', '読書データのダウンロードを開始しました。'],
  deleteAccount: ['删除账号', 'Delete account', 'アカウントを削除'],
  deleteIntro: ['删除会移除云书架、原书和阅读记录。请使用新的邮箱验证码确认。', 'Account deletion removes your cloud library, book files and reading records. Confirm with a new email code.', '削除するとクラウド本棚、本のファイル、読書記録が削除されます。メールに届く新しいコードで確認してください。'],
  deleteConfirm: ['确认永久删除账号', 'Permanently delete account', 'アカウントを完全に削除'],
  reauthRequired: ['请获取并验证新的邮箱验证码。', 'Request and verify a fresh email code.', '新しいメール確認コードを取得して確認してください。'],
  deleted: ['账号已删除。', 'Your account was deleted.', 'アカウントを削除しました。'],
  retry: ['重试', 'Retry', '再試行'],
  invalidCode: ['验证码无效或已过期，请检查或重新发送。', 'The code is invalid or expired. Check it or request a new code.', 'コードが無効か期限切れです。確認するか、再送信してください。'],
  rateLimited: ['请求较频繁，请稍后再试。', 'Too many requests. Try again later.', 'リクエストが多すぎます。後でもう一度お試しください。'],
  invalid: ['请检查输入后重试。', 'Check your input and try again.', '入力内容を確認して再試行してください。'],
  stale: ['这条记录已经更新。请查看最新结果后再试。', 'This record changed. Check the latest version and try again.', '記録が更新されました。最新の内容を確認して再試行してください。'],
  failed: ['未完成操作，请重试。', 'The operation failed. Try again.', '操作を完了できませんでした。再試行してください。'],
}

function escapeHtml(value) {
  return value.replace(/[&<>"']/g, character => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[character])
}

export function renderAccount(locale = defaultLocale) {
  if (!Object.hasOwn(languages, locale)) locale = defaultLocale
  const index = locale === 'en' ? 1 : locale === 'ja' ? 2 : 0
  const messages = Object.fromEntries(Object.entries(copy).map(([key, values]) => [key, values[index]]))
  const t = key => escapeHtml(messages[key])
  const privacyLink = `<a class="text-link" href="${sitePath(locale, 'privacy')}">${escapeHtml(layoutCopy[locale].privacy)}</a>`

  return `
  <section class="page-intro account-intro" aria-labelledby="account-title">
    <div class="container">
      <h1 id="account-title">${t('title')}</h1>
      <p>${t('intro')}</p>
    </div>
  </section>
  <div class="container account-workspace" data-account data-copy="${escapeHtml(JSON.stringify(messages))}">
    <noscript><p>${t('needJavaScript')}</p></noscript>
    <div class="account-status-row">
      <p id="account-status" class="account-status" role="status" aria-live="polite"></p>
      <button id="account-retry" class="button button-secondary" type="button" hidden>${t('retry')}</button>
    </div>
    <section class="account-card account-auth" id="account-auth" aria-labelledby="account-auth-title" hidden>
      <h2 id="account-auth-title">${t('authTitle')}</h2>
      <p id="account-auth-intro">${t('authIntro')}</p>
      <p id="account-registration-closed" role="status" hidden>${t('registrationClosed')}</p>
      <form id="account-workos-form" class="account-form" hidden>
        <button class="button button-primary" type="submit">${t('workosSignIn')}</button>
      </form>
      <form id="account-email-form" class="account-form">
        <label>${t('email')}<input name="email" type="email" autocomplete="email" maxlength="254" required></label>
        <button class="button button-primary" type="submit">${t('sendCode')}</button>
      </form>
      <form id="account-code-form" class="account-form" hidden>
        <p id="account-code-email" class="account-meta"></p>
        <label>${t('code')}<input name="code" type="text" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" required></label>
        <div class="actions">
          <button class="button button-primary" type="submit">${t('verify')}</button>
          <button id="account-resend" class="button button-secondary" type="button">${t('sendCode')}</button>
          <button id="account-email-back" class="button button-secondary" type="button">${t('useAnotherEmail')}</button>
        </div>
      </form>
      <p class="account-meta">${privacyLink}</p>
    </section>

    <div id="account-dashboard" class="account-dashboard" hidden>
      <section class="account-card" aria-labelledby="account-library-title">
        <div class="account-heading">
          <div>
            <h2 id="account-library-title">${t('libraryTitle')}</h2>
            <p>${t('libraryIntro')}</p>
          </div>
          <div class="actions">
            <button id="account-refresh" class="button button-secondary" type="button">${t('refresh')}</button>
            <button id="account-sign-out" class="button button-secondary" type="button">${t('signOut')}</button>
          </div>
        </div>
        <p id="account-identity" class="account-meta"></p>
        <p id="account-last-sync" class="account-meta"></p>
        <div class="account-library-tools">
          <details class="account-tool">
            <summary>${t('importTitle')}</summary>
            <p>${t('importIntro')}</p>
            <form id="account-import" class="account-form">
              <label>${t('importLabel')}<input id="account-import-file" type="file" accept=".json,application/json" aria-describedby="account-import-summary"></label>
              <p id="account-import-summary" role="status"></p>
              <fieldset id="account-import-selection" hidden>
                <legend>${t('importSelection')}</legend>
                <div id="account-import-books" class="account-choice-list"></div>
              </fieldset>
              <button id="account-import-confirm" class="button button-primary" type="submit" hidden disabled>${t('importSubmit')}</button>
            </form>
          </details>
          <details class="account-tool">
            <summary>${t('uploads')}</summary>
            <p>${t('uploadIntro')}</p>
            <form id="account-upload" class="account-form">
              <label>${t('uploadFile')}<input name="book" type="file" accept=".epub,.txt,.pdf" required></label>
              <button class="button button-primary" type="submit">${t('uploads')}</button>
            </form>
          </details>
        </div>
        <div id="account-library" class="account-library"></div>
      </section>

      <section class="account-card" aria-labelledby="account-data-title">
        <h2 id="account-data-title">${t('accountData')}</h2>
        <h3>${t('devices')}</h3>
        <ul id="account-devices" class="account-devices"></ul>
        <div class="actions">
          <button id="account-export" class="button button-secondary" type="button">${t('export')}</button>
          ${privacyLink}
        </div>
        <p class="account-meta">${t('exportDescription')}</p>
        <details class="account-tool account-delete">
          <summary>${t('deleteAccount')}</summary>
          <p>${t('deleteIntro')}</p>
          <form id="account-delete-start" class="account-form">
            <button class="button button-secondary" type="submit">${t('sendCode')}</button>
          </form>
          <form id="account-delete-confirm" class="account-form" hidden>
            <label>${t('code')}<input name="code" type="text" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" required></label>
            <button class="button account-danger" type="submit">${t('deleteConfirm')}</button>
          </form>
        </details>
      </section>
    </div>
  </div>`
}
