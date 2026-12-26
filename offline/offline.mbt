///|
#external
type JsDb

///|
#external
type JsVal

///|
extern "js" fn js_null() -> JsVal = "() => null"

///|
extern "js" fn js_number(n : Double) -> JsVal = "(n) => n"

///|
extern "js" fn js_text(s : String) -> JsVal = "(s) => s"

///|
extern "js" fn kind(v : JsVal) -> Int32 = "(v) => v === null ? 0 : typeof v === 'number' ? 1 : 2"

///|
extern "js" fn to_number(v : JsVal) -> Double = "(v) => v"

///|
extern "js" fn to_text(v : JsVal) -> String = "(v) => String(v)"

///|
/// `sqlite3` is SQLite's own WebAssembly build, put there before this module is used.
extern "js" fn open_memory() -> JsDb = "() => new globalThis.sqlite3.oo1.DB(':memory:')"

///|
extern "js" fn close_db(db : JsDb) -> Unit = "(db) => { db.close() }"

///|
extern "js" fn run(
  db : JsDb,
  sql : String,
  args : FixedArray[JsVal],
  failed : FixedArray[String],
) -> FixedArray[FixedArray[JsVal]] =
  #|(db, sql, args, failed) => {
  #|  try {
  #|    return db.exec({ sql, bind: args.length ? args : undefined, rowMode: 'array', returnValue: 'resultRows' });
  #|  } catch (e) { failed[0] = String(e) || 'failed'; return []; }
  #|}

///|
priv struct Wasm {
  db : JsDb
}

///|
impl @db.Sql for Wasm with fn query(self, sql, args) {
  let failed = FixedArray::make(1, "")
  let rows = run(
    self.db,
    sql,
    FixedArray::from_array(
      args.map(a => {
        match a {
          Null => js_null()
          Integer(n) => js_number(n.to_double())
          Real(x) => js_number(x)
          Text(s) => js_text(s)
        }
      }),
    ),
    failed,
  )
  if failed[0] != "" {
    raise @db.SqlError(failed[0])
  }
  Array::makei(rows.length(), i => {
    let r = rows[i]
    Array::makei(r.length(), j => {
      let v = r[j]
      match kind(v) {
        0 => @db.Null
        1 => {
          let x = to_number(v)
          if x == x.floor() {
            @db.Integer(x.to_int64())
          } else {
            @db.Real(x)
          }
        }
        _ => @db.Text(to_text(v))
      }
    })
  })
}

///|
impl @db.Sql for Wasm with fn close(self) {
  close_db(self.db)
}

///|
extern "js" fn iso_now() -> String = "() => new Date().toISOString().replace('T', ' ').replace('Z', '')"

///|
let app : Ref[@standin.Pages?] = Ref(None)

///|
fn empty() -> @scoring.Store {
  { db: { sql: Wasm::{ db: open_memory(), }, now: iso_now, }, }
}

///|
fn become(store : @scoring.Store) -> Unit {
  if app.val is Some(old) {
    old.store.db.sql.close()
  }
  app.val = Some({ store, place: "browser", })
}

///|
/// Starts from what was kept: the server's copy, what the judge had changed since, and what was
/// sent without an answer. Returns what went wrong, or "".
#export_name("start")
pub fn start(snapshot : String, changes : String, sent : String) -> String {
  try {
    let store = empty()
    let scratch = empty()
    defer scratch.db.sql.close()
    store.pick_up(scratch, 1, snapshot, changes, sent)
    become(store)
    ""
  } catch {
    e => "\{e}"
  }
}

///|
/// Call just before sending `changes()`.
#export_name("mark_sent")
pub fn mark_sent() -> String {
  guard app.val is Some(app) else { return "not started" }
  try {
    app.store.mark_sent()
    ""
  } catch {
    @db.SqlError(e) => e
  }
}

///|
/// Moves to a fresh copy from the server, once what was sent is in it, with whatever the judge has
/// done meanwhile.
#export_name("refresh")
pub fn refresh(snapshot : String) -> String {
  guard app.val is Some(old) else { return "not started" }
  try {
    let store = empty()
    store.load(snapshot, 1)
    store.take_over(old.store, 1)
    become(store)
    ""
  } catch {
    e => "\{e}"
  }
}

///|
/// A request, answered as JSON: status, location, kind, body.
#export_name("handle")
pub fn handle(meth : String, path : String, body : String) -> String {
  guard app.val is Some(app) else { return "" }
  let r = app.handle(meth, path, body)
  let out : Json = {
    "status": r.status,
    "location": r.header("location").unwrap_or(""),
    "kind": r.header("content-type").unwrap_or(""),
    "body": r.body,
  }
  out.stringify()
}

///|
/// What to upload, or "" for nothing.
#export_name("changes")
pub fn changes() -> String {
  guard app.val is Some(app) else { return "" }
  let c = app.store.offline_changes(1) catch { _ => return "" }
  if c.scores.is_empty() && c.cleared.is_empty() && c.settings is None {
    ""
  } else {
    Json(c).stringify()
  }
}
