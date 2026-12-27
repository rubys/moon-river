///|
#external
priv type JsDb

///|
#external
priv type JsVal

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
extern "js" fn iso_now() -> String = "() => new Date().toISOString().replace('T', ' ').replace('Z', '000')"

///|
/// `order` puts so many couples in a random order: each one's place, once.
extern "js" fn order(n : Int32) -> FixedArray[Int32] =
  #|(n) => {
  #|  const places = Array.from({ length: n }, (_, i) => i);
  #|  if (globalThis.dealInOrder) return places.filter((_, i) => i % 2 == 0).concat(places.filter((_, i) => i % 2));
  #|  for (let i = n - 1; i > 0; i--) {
  #|    const j = crypto.getRandomValues(new Uint32Array(1))[0] % (i + 1);
  #|    [places[i], places[j]] = [places[j], places[i]];
  #|  }
  #|  return places;
  #|}

///|
/// The judge's copy and how to draw from it.
priv struct Desk {
  judge : Int64
  setup : @app.Setup
  store : @scoring.Store
}

///|
let desk : Ref[Desk?] = Ref(None)

///|
fn empty() -> @scoring.Store {
  { db: { sql: Wasm::{ db: open_memory(), }, now: iso_now, }, }
}

///|
fn become(new : Desk) -> Unit {
  if desk.val is Some(old) {
    old.store.db.sql.close()
  }
  desk.val = Some(new)
}

///|
/// Starts from what was kept: how the site is set up, the server's copy, what the judge had changed
/// since, and what was sent without an answer. Returns what went wrong, or "".
#export_name("start")
pub fn start(
  judge : Int32,
  setup : String,
  snapshot : String,
  changes : String,
  sent : String,
) -> String {
  let judge = judge.to_int64()
  let store = empty()
  try {
    let setup : @app.Setup = @json.from_json(@json.parse(setup))
    let scratch = empty()
    defer scratch.db.sql.close()
    store.pick_up(scratch, judge, snapshot, changes, sent)
    become({ judge, setup, store, })
    ""
  } catch {
    e => {
      store.db.sql.close()
      "\{e}"
    }
  }
}

///|
/// Call just before sending `changes()`.
#export_name("mark_sent")
pub fn mark_sent() -> String {
  guard desk.val is Some(desk) else { return "not started" }
  try {
    desk.store.mark_sent()
    ""
  } catch {
    @db.SqlError(e) => e
  }
}

///|
/// Moves to a fresh copy from the server, once what was sent is in it, with whatever the judge has
/// done meanwhile.
#export_name("refresh")
pub fn refresh(setup : String, snapshot : String) -> String {
  guard desk.val is Some(old) else { return "not started" }
  let store = empty()
  try {
    let setup : @app.Setup = @json.from_json(@json.parse(setup))
    store.load(snapshot, old.judge)
    store.take_over(old.store, old.judge)
    become({ judge: old.judge, setup, store, })
    ""
  } catch {
    e => {
      store.db.sql.close()
      "\{e}"
    }
  }
}

///|
/// A request, answered as JSON: status, headers, body. `headers` is JSON too, names in lower case.
#export_name("handle")
pub fn handle(
  meth : String,
  target : String,
  headers : String,
  body : String,
) -> String {
  guard desk.val is Some(desk) else { return "" }
  let site = desk.setup.site(desk.store.db, n => {
    let places = order(n)
    Array::makei(n, i => places[i])
  })
  let response = try {
    let headers : Map[String, String] = @json.from_json(@json.parse(headers))
    site.handle(@web.Request::new(meth, target, headers, @utf8.encode(body)), {
      user: None,
      here: true,
    }).response
  } catch {
    e => @web.Response::text("Bad request: \{e}", status=400)
  }
  let answer : Json = {
    "status": response.status,
    "headers": Json::array(
      response.headers.map(h => {
        Json::array([Json::string(h.0), Json::string(h.1)])
      }),
    ),
    "body": response.body,
  }
  answer.stringify()
}

///|
/// How many of the judge's scores and settings the server doesn't have yet.
#export_name("unsent")
pub fn unsent() -> Int32 {
  guard desk.val is Some(desk) else { return 0 }
  desk.store.unsent(desk.judge) catch {
    _ => 0
  }
}

///|
/// What to upload, or "" for nothing. One that starts with "failed" couldn't be read, and mustn't
/// replace what's kept.
#export_name("changes")
pub fn changes() -> String {
  guard desk.val is Some(desk) else { return "failed: not started" }
  let c = desk.store.offline_changes(desk.judge) catch {
    @db.SqlError(e) => return "failed: \{e}"
  }
  if c.scores.is_empty() && c.cleared.is_empty() && c.settings is None {
    ""
  } else {
    Json(c).stringify()
  }
}
