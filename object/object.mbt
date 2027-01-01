///|
#external
pub type JsDb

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
/// `db` is the Durable Object's own SQLite, one statement at a time. It has no BEGIN: the shell runs
/// each request in a transaction instead, and undoes it if this asked for that.
extern "js" fn run(
  db : JsDb,
  sql : String,
  args : FixedArray[JsVal],
  failed : FixedArray[String],
) -> FixedArray[FixedArray[JsVal]] =
  #|(db, sql, args, failed) => {
  #|  try { return db.run(sql, args); } catch (e) { failed[0] = String(e) || 'failed'; return []; }
  #|}

///|
priv struct Object {
  db : JsDb
}

///|
impl @db.Sql for Object with fn query(self, sql, args) {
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
impl @db.Sql for Object with fn close(self) {
  ignore(self)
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
/// Which event it is, where it's served, and what's known of whoever is asking, as the shell gives them. What isn't
/// known is left out: null wouldn't do.
#derive(FromJson)
priv struct Told {
  name : String
  root : String
  owner : String
  locale : String
  logo : String
  /// Who signed in, if anyone did.
  user : String?
  sites : String?
  owned : Array[String]
  trust : Int32
  /// Whether anyone may do anything, which only the comparisons with Rails are ever told.
  open : Bool
}

///|
fn site(db : JsDb, told : Told, head : String, started : String) -> @app.Site {
  {
    db: { sql: Object::{ db, }, now: iso_now, },
    name: told.name,
    root: told.root,
    assets: "",
    locale: told.locale,
    logo: told.logo,
    head,
    papersize: None,
    cable: None,
    region: None,
    read_only: false,
    storage: None,
    cloud: None,
    seal: None,
    host: None,
    deal: n => {
      let places = order(n)
      Array::makei(n, i => places[i])
    },
    new_key: () => "",
    auth: if told.open {
      None
    } else {
      Some({
        owner: told.owner,
        known: Told({
          sites: told.sites,
          owned: told.owned,
          trust: told.trust.to_int64(),
        }),
      })
    },
    index: None,
    maps: {},
    demo: None,
    campfire: None,
    creates: false,
    started,
    other: None,
    report: why => println(why),
    offline: false,
  }
}

///|
fn update(b : @app.Broadcast) -> Json {
  { "stream": b.stream, "data": b.markup() }
}

///|
/// A request, answered as JSON: status, headers, body, and the live updates to send.
#export_name("handle")
pub fn handle(
  db : JsDb,
  told : String,
  head : String,
  started : String,
  meth : String,
  target : String,
  headers : String,
  body : Bytes,
) -> String {
  // For the log, if it may have changed something.
  let mut asked = Json::null()
  let answer : @app.Answer = try {
    let told : Told = @json.from_json(@json.parse(told))
    let headers : Map[String, String] = @json.from_json(@json.parse(headers))
    let request = @web.Request::new(meth, target, headers, body)
    if !(request.meth is "GET") {
      let sent = request.sent(@web.cut(target, "?").1.unwrap_or(""))
      sent["remote_user"] = Json::string(told.user.unwrap_or("-"))
      sent["uri"] = Json::string(@web.clean(target))
      asked = Json::object(sent)
    }
    site(db, told, head, started).handle(request, {
      user: told.user,
      here: told.open,
    })
  } catch {
    e =>
      {
        response: @web.Response::text("Bad request: \{e}", status=400),
        broadcasts: [],
      }
  }
  let out : Json = {
    "status": answer.response.status,
    "headers": Json::array(
      answer.response.headers.map(h => {
        Json::array([Json::string(h.0), Json::string(h.1)])
      }),
    ),
    "body": answer.response.body,
    // The shell can send those in public/. It has nothing to make PDFs with, yet.
    "file": answer.response.file.unwrap_or(""),
    "print": !answer.response.print.is_empty(),
    "asked": asked,
    "updates": Json::array(answer.broadcasts.map(update)),
  }
  out.stringify()
}

///|
/// The heat that's on now, for a page that has just joined.
#export_name("heat_now")
pub fn heat_now(db : JsDb, told : String) -> String {
  try {
    let told : Told = @json.from_json(@json.parse(told))
    update(site(db, told, "", "").heat_now()).stringify()
  } catch {
    _ => ""
  }
}

///|
/// Whether a path can be seen without signing in, so that the event needn't be woken to refuse it.
#export_name("is_public")
pub fn is_public(root : String, path : String) -> Bool {
  @app.is_public(root, path)
}

///|
/// Checks an Authorization header against the people who came with an event: `db` has those, as the index does. What
/// the event needs to know of whoever it is, as JSON, or "" if it's nobody.
#export_name("sign_in")
pub fn sign_in(db : JsDb, owner : String, header : String) -> String {
  try {
    guard @web.basic(header) is Some((name, password)) && name != "" else {
      return ""
    }
    let index : @db.Db = { sql: Object::{ db, }, now: iso_now, }
    guard index
      .query("SELECT password FROM users WHERE userid = ?", [Text(name)])
      .iter()
      .any(row => row is [Text(line)] && @web.opens(line, name, password)) else {
      return ""
    }
    let known = @app.Asker::of(index, name, owner)
    let out : Map[String, Json] = {
      "user": Json::string(name),
      "owned": Json::array(known.owned.map(s => Json::string(s))),
      "trust": Json::number(known.trust.to_double()),
    }
    if known.sites is Some(sites) {
      out["sites"] = Json::string(sites)
    }
    Json::object(out).stringify()
  } catch {
    e => {
      println("sign in: \{e}")
      ""
    }
  }
}

///|
/// An address in the bucket that `cloud` says, as JSON, for a request that has these headers. "" if that can't be read.
/// (What can raise comes out to JavaScript as something else than text.)
#export_name("address")
pub fn address(
  cloud : String,
  meth : String,
  key : String,
  now : Double,
  headers : String,
  query : String,
) -> String {
  try {
    let of : Map[String, String] = @json.from_json(@json.parse(cloud))
    let part = (name : String) => of.get(name).unwrap_or("")
    let cloud : @cloud.Cloud = {
      endpoint: part("endpoint"),
      bucket: part("bucket"),
      region: part("region"),
      id: part("id"),
      secret: part("secret"),
    }
    cloud.address(
      meth,
      key,
      now=now.to_int64(),
      lasting=300,
      headers=@json.from_json(@json.parse(headers)),
      query=@json.from_json(@json.parse(query)),
    )
  } catch {
    _ => ""
  }
}

///|
/// When to say that an event was changed, given what was last said.
#export_name("after")
pub fn after(now : Double, before : String) -> String {
  @cloud.after(now.to_int64(), before)
}

///|
/// The name of the `n`th copy of an event in a host's turn.
#export_name("copy")
pub fn copy(name : String, turn : String, n : Int32) -> String {
  @cloud.copy(name, turn, n)
}

///|
/// What to ask the bucket for, to have those after the `n`th listed: names and values, as JSON.
#export_name("listing")
pub fn listing(name : String, turn : String, n : Int32) -> String {
  ToJson::to_json(@cloud.listing(name, turn, n)).stringify()
}

///|
/// The number of the last in a listing, and whether there are more to list, as JSON.
#export_name("newest")
pub fn newest(listing : String, name : String, turn : String) -> String {
  ToJson::to_json(@cloud.newest(listing, @cloud.folder(name, turn))).stringify()
}

///|
/// What this host is to do about an event, given what the admin's machine says of it (moving/), whose turn's it has, and the copy that began
/// from: the act, and the copy that goes with it if there's one. "" for `turn` if it has none.
#export_name("act")
pub fn act(
  said : String,
  host : String,
  turn : String,
  from : String,
) -> String {
  try {
    let said : @moving.Said = @json.from_json(@json.parse(said))
    let disk : @moving.Disk? = if turn == "" {
      None
    } else {
      Some({ turn, from, unsent: false, })
    }
    let (act, copy) = match said.act(host, disk) {
      Open => ("Open", "")
      Close => ("Close", "")
      Wait => ("Wait", "")
      Again => ("Again", "")
      Coming => ("Coming", "")
      Load(copy) => ("Load", copy)
      Newest => ("Newest", "")
      Ready => ("Ready", "")
      Away(_) => ("Away", "")
      Elsewhere => ("Elsewhere", "")
    }
    let out : Json = {
      "act": act,
      "copy": copy,
      "folder": said.folder(),
      "next": said.next_folder(),
    }
    out.stringify()
  } catch {
    e => {
      println("what's said of an event can't be read: \{e}")
      ""
    }
  }
}
