import { readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const [workspaceLock, destination, architecture] = process.argv.slice(2);
const { packages, lockfileVersion } = JSON.parse(await readFile(workspaceLock, 'utf8'));
const dependency = '@huggingface/transformers';
const manifest = {
  name: 'seareader-macos-translation',
  version: '1.0.0',
  private: true,
  dependencies: { [dependency]: packages['node_modules/' + dependency].version },
};
const selected = { '': manifest };

// Upstream Node packages starting with the current pinned Windows runtime omit
// the Darwin x64 library. Keep the last verified x64 runtime isolated here.
if (architecture === 'x64') {
  packages['node_modules/' + dependency].dependencies['onnxruntime-node'] = '1.23.2';
  packages['node_modules/onnxruntime-node'] = {
    version: '1.23.2',
    resolved: 'https://registry.npmmirror.com/onnxruntime-node/-/onnxruntime-node-1.23.2.tgz',
    integrity: 'sha512-OBTsG0W8ddBVOeVVVychpVBS87A9YV5sa2hJ6lc025T97Le+J4v++PwSC4XFs1C62SWyNdof0Mh4KvnZgtt4aw==',
    license: 'MIT',
    // The other package dependencies are used only by the scripted installer.
    dependencies: { 'onnxruntime-common': '1.23.2' },
  };
  packages['node_modules/onnxruntime-common'] = {
    version: '1.23.2',
    resolved: 'https://registry.npmmirror.com/onnxruntime-common/-/onnxruntime-common-1.23.2.tgz',
    integrity: 'sha512-5LFsC9Dukzp2WV6kNHYLNzp8sT6V02IubLCbzw2Xd6X5GOlr65gAX6xiJwyi2URJol/s71gaQLC5F2C25AAR2w==',
    license: 'MIT',
  };
}

function include(name, parent = '', optional = false) {
  let location = parent ? parent + '/node_modules/' + name : 'node_modules/' + name;
  while (!packages[location] && parent) {
    parent = parent.slice(0, Math.max(0, parent.lastIndexOf('/node_modules/')));
    location = parent ? parent + '/node_modules/' + name : 'node_modules/' + name;
  }
  if (selected[location]) return;
  if (!packages[location]) {
    if (optional) return;
    throw new Error('Missing locked package: ' + name);
  }
  const entry = { ...packages[location] };
  delete entry.dev;
  const mirror = process.env.SEAREADER_MACOS_NPM_REGISTRY;
  if (mirror && entry.resolved?.startsWith('https://registry.npmmirror.com/')) {
    entry.resolved = new URL(entry.resolved.slice('https://registry.npmmirror.com/'.length), mirror.replace(/\/?$/, '/')).href;
  }
  selected[location] = entry;
  for (const child of Object.keys(entry.dependencies ?? {})) {
    if (!Object.hasOwn(entry.optionalDependencies ?? {}, child)) include(child, location);
  }
  for (const child of Object.keys(entry.optionalDependencies ?? {})) include(child, location, true);
}

include(dependency);
const lock = { name: manifest.name, version: manifest.version, lockfileVersion, requires: true, packages: selected };
await writeFile(join(destination, 'package.json'), JSON.stringify(manifest, null, 2));
await writeFile(join(destination, 'package-lock.json'), JSON.stringify(lock, null, 2));
