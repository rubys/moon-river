// Runs the Worker in Cloudflare's own runtime, on this machine, for the checks.
import { createRequire } from 'node:module'; import { mkdtempSync, readFileSync, rmSync } from 'node:fs'; import { tmpdir } from 'node:os';
const { Miniflare } = createRequire(new URL('../test/package.json', import.meta.url))('miniflare');
const here = new URL('.', import.meta.url).pathname, set = JSON.parse(readFileSync(here + 'wrangler.jsonc', 'utf8').replace(/^\s*\/\/.*$/gm, ''));
export const KEY = 'a key for the checks';
/** Set up as wrangler.jsonc says, but for what's in `bindings`. `kept`: a folder for what it stores, which is left there.
 * `around`: a module to run in place of worker.js, which it can import. */
export async function run(bindings = {}, port = 0, kept, around) {
  const keep = kept ?? mkdtempSync(tmpdir() + '/object-');
  const mf = new Miniflare({ port, host: '127.0.0.1', cf: false, modulesRoot: here, modules: [...(around ? [{ type: 'ESModule', path: here + 'around.js', contents: around }] : []), { type: 'ESModule', path: here + set.main, contents: readFileSync(here + set.main, 'utf8') }, { type: 'CompiledWasm', path: here + 'sqlite3.wasm', contents: readFileSync(here + 'sqlite3.wasm') }], compatibilityDate: set.compatibility_date,
    durableObjects: Object.fromEntries(set.durable_objects.bindings.map(b => [b.name, { className: b.class_name, useSQLite: true }])), durableObjectsPersist: keep, defaultPersistRoot: keep,
    assets: { directory: here + set.assets.directory, binding: set.assets.binding, assetConfig: { html_handling: set.assets.html_handling }, routerConfig: { has_user_worker: true } },
    bindings: Object.fromEntries(Object.entries({ ADMIN_KEY: KEY, ...bindings }).filter(([, v]) => v !== undefined)) });
  const url = String(await mf.ready).replace(/\/$/, '');
  return { url, port: +new URL(url).port, minute: async () => (await mf.getWorker()).scheduled(), stop: async () => { await mf.dispose(); if (!kept) rmSync(keep, { recursive: true, force: true }); } };
}
