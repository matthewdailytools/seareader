import assert from 'node:assert/strict';
import { languages, sitePath } from '../src/i18n.mjs';

const pagesByLocale = Object.keys(languages).flatMap((locale) =>
  ['home', 'download', 'sync', 'account', 'privacy'].map((page) => ({ locale, page, path: sitePath(locale, page) })));
const assets = [
  ['/assets/site.css', /^text\/css\b/i],
  ['/assets/platform.mjs', /^(?:text|application)\/(?:java|ecma)script\b/i],
  ['/assets/account.css', /^text\/css\b/i],
  ['/assets/account-client.mjs', /^(?:text|application)\/(?:java|ecma)script\b/i],
  ['/assets/logo.png', /^image\/png\b/i],
  ['/assets/windows-library.png', /^image\/png\b/i],
  ['/assets/iphone-reader.png', /^image\/png\b/i],
];
const unavailablePaths = [
  '/package.json', '/wrangler.jsonc', '/src/platform.mjs', '/AGENTS.md', '/.git/config', '/Download/',
];

export async function runSmoke(baseUrl) {
  const base = new URL(baseUrl);
  const request = (path, options) => fetch(new URL(path, base), {
    signal: AbortSignal.timeout(10_000),
    ...options,
  });
  const pages = new Map(await Promise.all(pagesByLocale.map(async ({ locale, page, path }) => {
    const response = await request(path, { redirect: 'manual' });
    assert.equal(response.status, 200, `${path} must load directly`);
    assert.match(response.headers.get('content-type') ?? '', /^text\/html\b/i, path);
    const html = await response.text();
    assert.match(html, /<title>[^<]*SeaReader/i, path);
    assert.ok(html.includes(`<html lang="${locale}">`), path);
    for (const targetLocale of Object.keys(languages)) {
      assert.ok(html.includes(`hreflang="${targetLocale}" href="${sitePath(targetLocale, page)}"`), path);
    }
    assert.equal(html.includes('src="/assets/account-client.mjs"'), page === 'account');
    return [path, html];
  })));

  for (const locale of Object.keys(languages)) {
    const homepage = pages.get(sitePath(locale, 'home'));
    const downloadLinks = [...homepage.matchAll(/<a\b(?=[^>]*\sdata-download-link(?:[=\s>]))[^>]*>/gi)];
    assert.ok(downloadLinks.length > 0, 'homepage has a download call to action');
    for (const [link] of downloadLinks) {
      assert.ok(link.includes(`href="${sitePath(locale, 'download')}"`), 'download links work with JavaScript disabled');
    }
  }

  for (const [path, html] of pages) {
    const links = [...html.matchAll(/<a\b[^>]*?\shref=(["'])(.*?)\1/gi)].map((match) => match[2]);
    for (const href of links) {
      const destination = new URL(href, new URL(path, base));
      if (destination.origin !== base.origin) continue;

      const location = `${path} links to ${href}`;
      const target = pages.get(destination.pathname);
      assert.ok(target, `${location}, which is missing from the site`);
      if (destination.hash) {
        const ids = [...target.matchAll(/\sid=(["'])(.*?)\1/gi)].map((match) => match[2]);
        const fragment = decodeURIComponent(destination.hash.slice(1));
        assert.ok(ids.includes(fragment), `${location}, but the anchor is missing`);
      }
    }
  }

  await Promise.all([
    ...[['en-US', 'en'], ['ja_JP', 'ja'], ['zh-Hans-CN', 'zh-Hans']].map(async ([locale, expected]) => {
      const result = await request(`/auth/native/result?locale=${locale}&status=failed`);
      assert.equal(result.status, 200);
      assert.ok((await result.text()).includes(`<html lang="${expected}">`), locale);
    }),
    ...pagesByLocale.map(({ path }) => path).filter((path) => path !== '/').map(async (canonical) => {
      const response = await request(canonical.slice(0, -1));
      assert.equal(response.status, 200, canonical);
      assert.equal(new URL(response.url).pathname, canonical, 'slashless URL reaches the canonical page');
      await response.body?.cancel();
    }),
    ...assets.map(async ([asset, contentType]) => {
      const response = await request(asset, { redirect: 'manual' });
      assert.equal(response.status, 200, asset);
      assert.match(response.headers.get('content-type') ?? '', contentType, asset);
      assert.ok((await response.arrayBuffer()).byteLength > 0, `${asset} is empty`);
    }),
    ...unavailablePaths.map(async (path) => {
      const response = await request(path, { redirect: 'manual' });
      assert.equal(response.status, 404, `${path} should not be exposed`);
      await response.body?.cancel();
    }),
    ...Object.entries(languages).map(async ([locale, { prefix }]) => {
      const response = await request(`${prefix}/sea-reader-missing-page/`, { redirect: 'manual' });
      assert.equal(response.status, 404);
      const html = await response.text();
      assert.match(html, /<title>[^<]*SeaReader/i);
      assert.match(html, /\b404\b/);
      assert.ok(html.includes(`<html lang="${locale}">`));
    }),
    (async () => {
      const response = await request('/api/v1/sync/snapshot', { redirect: 'manual' });
      assert.equal(response.status, 401);
      assert.match(response.headers.get('cache-control') ?? '', /no-store/);
      assert.deepEqual(await response.json(), { error: 'unauthenticated' });
    })(),
    (async () => {
      const response = await request('/auth/callback', { redirect: 'manual' });
      assert.equal(response.status, 303);
      assert.equal(response.headers.get('location'), '/account/?workos=failed');
    })(),
  ]);
}
