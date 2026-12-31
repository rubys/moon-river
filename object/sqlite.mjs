// SQLite itself, for a database in memory: what an event's object has can't be had as a file otherwise. This calls
// SQLite's own build directly, as the JavaScript that comes with it makes code as it starts, which Cloudflare doesn't allow.
import wasm from './sqlite3.wasm';

const NOMEM = 7, ROW = 100, DONE = 101, TRANSIENT = -1, PAGE = 65536, MOST = 32768;
const text = new TextEncoder(), from = new TextDecoder();
let lib;
function start() {
  const memory = new WebAssembly.Memory({ initial: 128, maximum: MOST });
  const view = () => new DataView(memory.buffer), now = () => Date.now();
  const known = {
    emscripten_date_now: now, emscripten_get_now: now, emscripten_get_heap_max: () => MOST * PAGE, _tzset_js() { },
    emscripten_resize_heap(size) { try { memory.grow(Math.ceil(((size >>> 0) - memory.buffer.byteLength) / PAGE)); return 1; } catch { return 0; } },
    environ_sizes_get(count, size) { view().setUint32(count, 0, true); view().setUint32(size, 0, true); return 0; }, environ_get: () => 0,
    clock_time_get(_, __, to) { view().setBigUint64(to, BigInt(now()) * 1000000n, true); return 0; },
  };
  const imports = {};
  // The rest is files, and there are none: "not here" (ENOSYS).
  for (const { module, name, kind } of WebAssembly.Module.imports(wasm)) (imports[module] ??= {})[name] = kind === 'memory' ? memory : known[name] ?? (() => name.startsWith('__syscall') ? -52 : 52);
  const { exports } = new WebAssembly.Instance(wasm, imports);
  exports.__wasm_call_ctors();
  if (exports.sqlite3_initialize()) throw new Error("SQLite didn't start");
  return { ...exports, memory, bytes: () => new Uint8Array(memory.buffer), view };
}

export class Database {
  /** An empty one, or one that's in these bytes. */
  constructor(bytes) {
    this.c = lib ??= start();
    const to = this.keep(new Uint8Array(4)), name = this.string(':memory:');
    try { const code = this.c.sqlite3_open(name, to); this.db = this.c.view().getUint32(to, true); this.check(code); } finally { this.c.sqlite3_free(to); this.c.sqlite3_free(name); }
    if (bytes) {
      // One that was kept with a log beside it says so, and can't have one here.
      if (bytes[18] === 2) { bytes = bytes.slice(); bytes[18] = bytes[19] = 1; }
      const main = this.string('main');
      // (1: SQLite frees it, 2: it can grow.)
      try { this.check(this.c.sqlite3_deserialize(this.db, main, this.keep(bytes), BigInt(bytes.length), BigInt(bytes.length), 1 | 2)); } finally { this.c.sqlite3_free(main); }
    }
    this.run('PRAGMA temp_store = MEMORY');
  }

  close() { this.c.sqlite3_close_v2(this.db); }

  keep(bytes) {
    const at = this.c.sqlite3_malloc(bytes.length || 1);
    if (!at) throw new Error('SQLite has no more memory');
    this.c.bytes().set(bytes, at);
    return at;
  }

  string(s) { return this.keep(text.encode(s + '\0')); }

  said(at) { const b = this.c.bytes(); return from.decode(b.slice(at, b.indexOf(0, at))); }

  check(code) { if (code) throw new Error(code === NOMEM ? 'SQLite has no more memory' : this.said(this.c.sqlite3_errmsg(this.db))); }

  /** Does one statement once for each of these rows of values, and gives the rows that come of it. */
  run(sql, given = [[]]) {
    const { c } = this, at = this.string(sql), to = this.keep(new Uint8Array(4)), rows = [];
    let s = 0;
    try {
      this.check(c.sqlite3_prepare_v2(this.db, at, -1, to, 0));
      s = c.view().getUint32(to, true);
      for (const values of given) {
        values.forEach((v, i) => this.check(this.bind(s, i + 1, v)));
        let code; while ((code = c.sqlite3_step(s)) === ROW) rows.push(Array.from({ length: c.sqlite3_column_count(s) }, (_, i) => this.column(s, i)));
        if (code !== DONE) this.check(code);
        this.check(c.sqlite3_reset(s));
      }
      return rows;
    } finally { c.sqlite3_finalize(s); c.sqlite3_free(at); c.sqlite3_free(to); }
  }

  bind(s, i, v) {
    const { c } = this;
    if (v === null) return c.sqlite3_bind_null(s, i);
    // As floating ones, as they come: a column that has whole ones makes them whole.
    if (typeof v === 'number') return c.sqlite3_bind_double(s, i, v);
    if (typeof v !== 'string') throw new Error("something that isn't text or a number");
    const bytes = text.encode(v), at = this.keep(bytes);
    try { return c.sqlite3_bind_text(s, i, at, bytes.length, TRANSIENT); } finally { c.sqlite3_free(at); }
  }

  column(s, i) {
    const { c } = this;
    switch (c.sqlite3_column_type(s, i)) {
      case 5: return null;
      case 1: case 2: return c.sqlite3_column_double(s, i);
      // (Its place first, and then its length, which is in bytes.)
      default: { const at = c.sqlite3_column_text(s, i); return from.decode(c.bytes().slice(at, at + c.sqlite3_column_bytes(s, i))); }
    }
  }

  /** The database as a file has it. */
  file() {
    const { c } = this, main = this.string('main'), size = this.keep(new Uint8Array(8));
    let at = 0;
    try {
      at = c.sqlite3_serialize(this.db, main, size, 0);
      if (!at) throw new Error('SQLite has no more memory');
      return c.bytes().slice(at, at + Number(c.view().getBigInt64(size, true)));
    } finally { c.sqlite3_free(at); c.sqlite3_free(main); c.sqlite3_free(size); }
  }
}
