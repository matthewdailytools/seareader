// Replay real model files into a fresh cache without contacting a model host.
// Pass a cache directory ending in <revision>/Xenova/opus-mt-zh-en (or en-zh).
import assert from 'node:assert/strict';
import { createReadStream } from 'node:fs';
import { mkdtemp, readdir, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, dirname, join, resolve } from 'node:path';
import { Readable } from 'node:stream';
import { setTimeout as delay } from 'node:timers/promises';
import { prepareModel } from '../../worker/translation-models.mjs';

if (!process.argv[2]) throw new Error('Supply an existing model directory');
const source = resolve(process.argv[2]);
const model = { name: 'Xenova/' + basename(source), revision: basename(dirname(dirname(source))) };
const cache = await mkdtemp(join(tmpdir(), 'seareader-model-'));
const originalFetch = globalThis.fetch;
let corrupt = false;
let requests = 0;
try {
  globalThis.fetch = async url => {
    requests++;
    if (corrupt) return new Response('invalid');
    const file = join(source, url.split('/resolve/' + model.revision + '/')[1]);
    const { size } = await stat(file);
    async function* chunks() {
      for await (const chunk of createReadStream(file, { highWaterMark: 512 * 1024 })) {
        await delay(8);
        yield chunk;
      }
    }
    return new Response(Readable.toWeb(Readable.from(chunks())), { headers: { 'Content-Length': size } });
  };
  const events = [];
  const root = await prepareModel(cache, model, true, event => events.push(event));
  assert(events.some(e => e.phase === 'downloading' && e.bytes > 0 && e.bytes < e.total));
  const last = events.at(-1);
  assert.equal(last.phase, 'verifying');
  assert.equal(last.bytes, last.total);
  assert(last.total > 0);
  console.log('PASS incremental download and verification', last.bytes, 'bytes');
  const before = requests;
  await prepareModel(cache, model, false);
  assert.equal(requests, before);
  const directory = join(root, model.name);
  await writeFile(join(directory, 'config.json'), 'broken');
  await assert.rejects(prepareModel(cache, model, false), /missing or corrupt/);
  corrupt = true;
  await assert.rejects(prepareModel(cache, model, true), /checksum mismatch/);
  assert.equal(requests, before + 2);
  assert(!(await readdir(directory)).some(name => name.endsWith('.part')));
  corrupt = false;
  await prepareModel(cache, model, true);
  assert.equal(requests, before + 3);
  console.log('PASS cached reuse, corrupt response rejection, temporary cleanup and selective retry');
} finally {
  globalThis.fetch = originalFetch;
  await rm(cache, { recursive: true, force: true });
}
