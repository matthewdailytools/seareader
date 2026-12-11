export function detectPlatform({ userAgent = "", platform = "", maxTouchPoints = 0 } = {}) {
  if (/CrOS|Chrome\s?OS/i.test(`${userAgent} ${platform}`) || /Windows Phone/i.test(userAgent)) {
    return null;
  }
  if (/Android/i.test(`${userAgent} ${platform}`)) return "android";
  if (/iPhone|iPad|iPod/i.test(`${userAgent} ${platform}`)) return "ios";
  if (/Windows NT/i.test(userAgent) || /^Win/i.test(platform)) return "windows";
  if (/Macintosh|Mac OS X/i.test(userAgent) || /^Mac/i.test(platform)) {
    return maxTouchPoints > 1 ? "ios" : "macos";
  }
  return null;
}

export function enhanceDownloadLinks(page, browser) {
  const platform = detectPlatform(browser);
  if (!platform) return;

  for (const link of page.querySelectorAll("[data-download-link]")) {
    const href = link.getAttribute("href");
    if (href) link.setAttribute("href", `${href.split("#", 1)[0]}#${platform}`);
  }
}

if (typeof document !== "undefined" && typeof navigator !== "undefined") {
  enhanceDownloadLinks(document, navigator);
}
