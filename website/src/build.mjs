import { copyFile, mkdir, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { renderAccount } from "./account.mjs";
import { renderDownloads } from "./download.mjs";
import { renderHome } from "./home.mjs";
import { defaultLocale, languages, layoutCopy, sitePath } from "./i18n.mjs";
import { renderPrivacy } from "./privacy.mjs";
import { renderSync } from "./sync.mjs";

const source = dirname(fileURLToPath(import.meta.url));
const repository = join(source, "../..");
const issueTracker = "https://github.com/matthewdailytools/seareader/issues";
const images = {
  "logo.png": "native/ios/Sources/Assets.xcassets/AppIcon.appiconset/SeaReader.png",
  "windows-library.png": "native/design/windows/light/home-wide.png",
  "iphone-reader.png": "native/ios/验收/2026-12-04/iPhone/warm-reader-hidden.png",
};

const pages = {
  home: renderHome,
  download: renderDownloads,
  sync: renderSync,
  account: renderAccount,
  privacy: renderPrivacy,
  notFound: renderNotFound,
};

function renderNotFound(locale) {
  const labels = layoutCopy[locale];
  return `<section class="page-intro container">
    <h1>${labels.missingTitle}</h1>
    <p>${labels.missingDescription}</p>
    <div class="actions">
      <a class="button button-primary" href="${sitePath(locale, "home")}">${labels.backHome}</a>
      <a class="button button-secondary" href="${sitePath(locale, "download")}">${labels.viewDownloads}</a>
    </div>
  </section>`;
}

function renderPage(locale, page, render) {
  const labels = layoutCopy[locale];
  const [title, description] = labels.metadata[page];
  const home = sitePath(locale, "home");
  const navigation = Object.entries(labels.navigation);
  const links = navigation.map(([key, name]) =>
    `<a href="${sitePath(locale, key)}"${key === page ? ' aria-current="page"' : ""}>${name}</a>`).join("\n          ");
  const footerLinks = [...navigation.slice(1), ["privacy", labels.privacy]].map(([key, name]) =>
    `<a href="${sitePath(locale, key)}">${name}</a>`).join("");
  const languagePage = page === "notFound" ? "home" : page;
  const languageLinks = Object.entries(languages).map(([key, { name }]) =>
    `<a href="${sitePath(key, languagePage)}" lang="${key}" hreflang="${key}"${key === locale && page !== "notFound" ? ' aria-current="page"' : ""}>${name}</a>`).join("\n          ");
  const alternateLinks = page === "notFound" ? '<meta name="robots" content="noindex">' : [
    ...Object.keys(languages).map((key) =>
      `<link rel="alternate" hreflang="${key}" href="${sitePath(key, page)}">`),
    `<link rel="alternate" hreflang="x-default" href="${sitePath(defaultLocale, page)}">`,
  ].join("\n  ");
  const pageAssets = {
    home: '<script type="module" src="/assets/platform.mjs"></script>',
    account: '<link rel="stylesheet" href="/assets/account.css">\n  <script type="module" src="/assets/account-client.mjs"></script>',
  };
  return `<!doctype html>
<html lang="${locale}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="description" content="${description}">
  <meta name="theme-color" content="#f6f3e9">
  <title>${title}</title>
  ${alternateLinks}
  <link rel="icon" type="image/png" href="/assets/logo.png">
  <link rel="stylesheet" href="/assets/site.css">
  ${pageAssets[page] ?? ""}
</head>
<body>
  <a class="skip-link" href="#main">${labels.skip}</a>
  <header class="site-header">
    <div class="container header-inner">
      <a class="brand" href="${home}"><img src="/assets/logo.png" alt="" width="38" height="38"><span>SeaReader</span></a>
      <div class="header-navigation">
        <nav class="site-nav" aria-label="${labels.mainNav}">
          ${links}
        </nav>
        <nav class="language-nav" aria-label="${labels.languages}">
          ${languageLinks}
        </nav>
      </div>
    </div>
  </header>
  <main id="main" tabindex="-1">
    ${render(locale)}
  </main>
  <footer class="site-footer">
    <div class="container footer-inner">
      <a class="brand" href="${home}">SeaReader</a>
      <nav aria-label="${labels.footerNav}">${footerLinks}<a href="${issueTracker}">${labels.feedback}</a></nav>
    </div>
  </footer>
</body>
</html>
`;
}

export async function buildSite(output) {
  const assets = join(output, "assets");
  await mkdir(assets, { recursive: true });
  for (const locale of Object.keys(languages)) {
    for (const [page, render] of Object.entries(pages)) {
      const path = sitePath(locale, page).slice(1);
      const destination = join(output, page === "notFound" ? path : join(path, "index.html"));
      await mkdir(dirname(destination), { recursive: true });
      await writeFile(destination, renderPage(locale, page, render));
    }
  }

  await Promise.all([
    copyFile(join(source, "_headers"), join(output, "_headers")),
    ...["site.css", "platform.mjs", "account.css", "account-client.mjs"].map((name) =>
      copyFile(join(source, name), join(assets, name))),
    ...Object.entries(images).map(([name, path]) => copyFile(join(repository, path), join(assets, name))),
  ]);
}
