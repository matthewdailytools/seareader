export function renderSync() {
  return `
    <section class="page-intro" aria-labelledby="sync-title">
      <div class="container">
        <p class="eyebrow">自动云同步尚未开放</p>
        <h1 id="sync-title">把阅读记录带到新设备</h1>
        <p>换设备时，先把同一份电子书导入新设备，再用 SeaReader 导出的 JSON 文件恢复可定位的续读位置和书签。</p>
        <div class="actions">
          <a class="button button-primary" href="#steps">查看迁移步骤</a>
          <a class="button button-secondary" href="/download/">查看客户端下载</a>
        </div>
      </div>
    </section>

    <section class="section" id="steps" aria-labelledby="steps-title">
      <div class="container">
        <div class="section-heading">
          <h2 id="steps-title">三步迁移阅读数据</h2>
          <p>请在两台设备上使用支持阅读数据交换的 SeaReader 版本。</p>
        </div>
        <ol class="guide-steps">
          <li class="guide-step">
            <h3>在原设备导出阅读数据</h3>
            <p>从 SeaReader 的设置导出 <code>.json</code> 文件，把它和同一份 EPUB、TXT 或 PDF 原书传到新设备。</p>
          </li>
          <li class="guide-step">
            <h3>在新设备导入原书</h3>
            <p>先把电子书导入 SeaReader 书库。应用按原文件内容匹配，同一份文件改名后仍可匹配。</p>
          </li>
          <li class="guide-step">
            <h3>核对并合并阅读数据</h3>
            <p>在新设备选择导出的 JSON 文件，核对预览中的匹配书目，再确认恢复或合并。回到书库打开原书，检查续读位置和书签。</p>
          </li>
        </ol>
      </div>
    </section>

    <section class="section" aria-labelledby="platform-guide-title">
      <div class="container">
        <div class="section-heading">
          <h2 id="platform-guide-title">各平台的设置入口</h2>
        </div>
        <div class="guide-platforms">
          <article class="guide-platform">
            <h3>Windows</h3>
            <p>在书库打开「设置」，选择「导出阅读数据」或「恢复阅读数据」。</p>
          </article>
          <article class="guide-platform">
            <h3>macOS</h3>
            <p>打开「SeaReader → 设置 → 数据」，选择「导出跨端阅读数据…」或「恢复跨端阅读数据…」。核对按钮上的「跨端」字样。</p>
          </article>
          <article class="guide-platform">
            <h3>iOS／iPadOS</h3>
            <p>打开「设置 → 阅读数据交换」，选择「导出阅读数据」或「导入阅读数据」。核对后点「合并到本机」。</p>
            <p>也可以从系统分享面板选择 SeaReader，再回到「阅读数据交换」，在「已共享的阅读数据」打开文件。</p>
          </article>
          <article class="guide-platform">
            <h3>Android</h3>
            <p>打开「设置 → 阅读数据交换」，选择「导出阅读数据」或「导入阅读数据」。核对后点「合并到本机」。</p>
          </article>
        </div>
      </div>
    </section>

    <section class="section" aria-labelledby="sync-faq-title">
      <div class="container">
        <div class="section-heading">
          <h2 id="sync-faq-title">常见问题</h2>
        </div>
        <div class="faq-list">
          <details>
            <summary>为什么显示缺少原书？</summary>
            <p>JSON 文件只包含阅读数据。请导入原设备使用的同一份电子书，再重新合并 JSON。同名的其他版本会被视为不同书目。</p>
          </details>
          <details>
            <summary>新设备已经读过这本书，合并会改动进度吗？</summary>
            <p>合并会保留新设备已经保存的阅读位置，补充缺少且可定位的记录。</p>
          </details>
          <details>
            <summary>高亮和笔记也可以迁移吗？</summary>
            <p>可迁移的记录取决于书籍格式、客户端版本和原文能否定位。遇到无法定位的提示时，可以回到原设备查看原有记录。</p>
          </details>
          <details>
            <summary>导出的文件里有哪些私人信息？</summary>
            <p>文件可能包含书目、私人笔记、摘录或 OCR 识别文字。迁移时请用你信任的方式传输，并留意收件人和存放位置。</p>
          </details>
        </div>
      </div>
    </section>

    <section class="section" aria-labelledby="future-sync-title">
      <div class="container">
        <div class="future-panel">
          <div class="section-heading">
            <p class="eyebrow">规划中</p>
            <h2 id="future-sync-title">跨设备云同步</h2>
          </div>
          <p>计划通过同一账号在 Windows、macOS、iOS／iPadOS 和 Android 间接续阅读。具体范围以发布说明为准。</p>
        </div>
      </div>
    </section>`
}
