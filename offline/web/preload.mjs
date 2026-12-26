// For the tests under Node only: bin/test.
import init from '../../test/node_modules/@sqlite.org/sqlite-wasm/dist/node.mjs';
globalThis.sqlite3 = await init({ print() {}, printErr() {} });
