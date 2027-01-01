// Runs the front in Cloudflare's own runtime, on this machine, for the checks.
import { createRequire } from 'node:module'; import { existsSync, readFileSync } from 'node:fs';
const { Miniflare } = createRequire(new URL('../test/package.json', import.meta.url))('miniflare');
const here = new URL('.', import.meta.url).pathname, set = JSON.parse(readFileSync(here + 'wrangler.jsonc', 'utf8').replace(/^\s*\/\/.*$/gm, ''));
/** `kept`: a folder for what it keeps. `object`: the port that Cloudflare's own events are at. `files`: a folder of those it's uploaded with. */
export async function run(bindings, kept, object, port = 0, files = here + set.assets.directory) {
  const mf = new Miniflare({ port, host: '127.0.0.1', cf: false, modulesRoot: here, modules: [{ type: 'ESModule', path: here + set.main, contents: readFileSync(process.env.FRONT ?? here + set.main, 'utf8') }], compatibilityDate: set.compatibility_date, kvNamespaces: set.kv_namespaces.map(k => k.binding), kvPersist: kept, serviceBindings: object ? { OBJECT: { external: { address: `127.0.0.1:${object}`, http: {} } } } : {}, ...(existsSync(files) ? { assets: { directory: files, binding: set.assets.binding, assetConfig: { html_handling: set.assets.html_handling }, routerConfig: { has_user_worker: true } } } : {}),
    bindings: { ...set.vars, ...bindings } });
  return { url: String(await mf.ready).replace(/\/$/, ''), stop: () => mf.dispose() };
}
