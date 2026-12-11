import assert from 'node:assert/strict';
import test from 'node:test';
import { platforms, renderDownloads } from '../src/download.mjs';
import { renderHome } from '../src/home.mjs';
import { detectPlatform, enhanceDownloadLinks } from '../src/platform.mjs';
import { renderSync } from '../src/sync.mjs';

const platformIds = ['android', 'ios', 'macos', 'windows'];

test('detects supported platforms and leaves other devices unselected', () => {
  const devices = [
    ['Windows', { userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' }, 'windows'],
    ['Mac', { userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)', platform: 'MacIntel' }, 'macos'],
    ['iPhone', { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)' }, 'ios'],
    ['iPad', { userAgent: 'Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X)' }, 'ios'],
    ['iPad desktop mode', {
      userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)', platform: 'MacIntel', maxTouchPoints: 5,
    }, 'ios'],
    ['Android with Linux in its UA', { userAgent: 'Mozilla/5.0 (Linux; Android 15; Pixel 6)' }, 'android'],
    ['ChromeOS', { userAgent: 'Mozilla/5.0 (X11; CrOS x86_64 16093.68.0)' }, null],
    ['desktop Linux', { userAgent: 'Mozilla/5.0 (X11; Linux x86_64)' }, null],
    ['unknown', { userAgent: 'SeaReaderTestBrowser/1.0' }, null],
    ['missing hints', undefined, null],
  ];

  for (const [device, hints, expected] of devices) {
    assert.equal(detectPlatform(hints), expected, device);
  }
});

test('suggests a platform on download links while retaining the generic link for unknown devices', () => {
  const links = Array.from({ length: 2 }, () => ({
    href: '/download/',
    setAttribute(name, value) { this[name] = value; },
    getAttribute(name) { return this[name] ?? null; },
  }));
  const document = {
    querySelectorAll(selector) {
      assert.equal(selector, '[data-download-link]');
      return links;
    },
  };

  enhanceDownloadLinks(document, { userAgent: 'Mozilla/5.0 (X11; Linux x86_64)' });
  assert.deepEqual(links.map(({ href }) => href), ['/download/', '/download/']);

  enhanceDownloadLinks(document, { userAgent: 'Mozilla/5.0 (Linux; Android 15)' });
  assert.deepEqual(links.map(({ href }) => href), ['/download/#android', '/download/#android']);
});

test('renders every platform anchor and the verified Windows release link', () => {
  assert.deepEqual(platforms.map(({ id }) => id).sort(), platformIds);
  const html = renderDownloads();

  for (const id of platformIds) {
    assert.match(html, new RegExp(`\\sid=(["'])${id}\\1`), `missing ${id} download anchor`);
  }

  const { release } = platforms.find(({ id }) => id === 'windows');
  assert.match(release.url, /^https:\/\/github\.com\/matthewdailytools\/seareader\/releases\/download\/[^/]+\/[^/]+\.zip$/i);
  assert.ok(html.includes(`href="${release.url}"`), 'Windows links directly to the portable ZIP');
  assert.match(release.sha256, /^[\da-f]{64}$/i);
});

test('explains the current JSON exchange and the need for the original book', () => {
  const html = renderSync();

  assert.match(html, /JSON/i);
  assert.match(html, /原书|原文件|original book/i);
});

test('shows invited native sync and the localized account link in every language', () => {
  const languages = [
    ['zh-Hans', /受邀用户/, '/account/'],
    ['en', /Invited testers/, '/en/account/'],
    ['ja', /招待を受けた方/, '/ja/account/'],
  ];
  for (const [locale, invitation, accountPath] of languages) {
    const sync = renderSync(locale);
    for (const html of [renderHome(locale), sync]) {
      assert.match(html, invitation);
      assert.match(html, /Windows.*macOS.*iOS.*iPadOS.*Android/);
    }
    assert.match(sync, /WorkOS/);
    assert.ok(sync.includes(`href="${accountPath}"`));
  }
});
