import { platforms } from "./download.mjs";

export function renderHome() {
  return `<section class="hero container" aria-labelledby="home-title">
    <div class="hero-copy">
      <h1 id="home-title">为你的电子书<br>准备的原生阅读器</h1>
      <p class="hero-description">导入 EPUB、TXT 和 PDF，按自己的习惯调整排版。离线也能阅读，下次打开就能接着读。</p>
      <div class="actions">
        <a class="button button-primary" href="/download/" data-download-link>查看下载</a>
        <a class="button button-secondary" href="/sync/">同步指南</a>
      </div>
    </div>
    <figure class="product-preview">
      <div class="device-stage">
        <div class="desktop-frame">
          <img src="/assets/windows-library.png" width="1267" height="780" fetchpriority="high" alt="Windows 版 SeaReader 的暖纸书库，展示书封和续读位置">
        </div>
        <div class="phone-frame">
          <img src="/assets/iphone-reader.png" width="1206" height="2622" alt="iPhone 版 SeaReader 的单页阅读界面">
        </div>
      </div>
      <figcaption>原生客户端预览</figcaption>
    </figure>
  </section>
  <section class="home-platforms" aria-labelledby="home-platforms-title">
    <div class="container home-platforms-inner">
      <h2 id="home-platforms-title">选择你的设备</h2>
      <ul class="home-platform-links">
        ${platforms.map(({ id, name }) => `<li><a href="/download/#${id}">${name}<span aria-hidden="true">↗</span></a></li>`).join("\n        ")}
      </ul>
    </div>
  </section>
  <section class="section container" aria-labelledby="home-transfer-title">
    <div class="home-transfer">
      <div>
        <h2 id="home-transfer-title">换设备，带上阅读记录</h2>
        <p>用阅读数据交换，把可恢复的进度与书签迁移到已导入同一原书的新设备。</p>
        <p class="home-sync-status">自动云同步尚未开放</p>
      </div>
      <a class="button button-secondary" href="/sync/">查看迁移步骤</a>
    </div>
  </section>`;
}
