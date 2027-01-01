// Scoring without a network: a judge's browser downloads the tables judging reads, draws the
// judge's pages itself with this same code, and later sends back what the judge changed. The
// download and the upload are showcase's (OfflineController), so either app can be behind it.

///|
/// What a browser needs besides the tables to draw the same pages: `Site`, but for what only the
/// server has.
#derive(ToJson, FromJson)
pub(all) struct Setup {
  name : String
  root : String
  assets : String
  locale : String
  logo : String
  head : String
  papersize : String?
  cable : String?
  region : String?
  machine : String?
  read_only : Bool
}

///|
fn Site::setup(self : Site) -> Setup {
  {
    name: self.name,
    root: self.root,
    assets: self.assets,
    locale: self.locale,
    logo: self.logo,
    head: self.head,
    papersize: self.papersize,
    cable: self.cable,
    region: if self.region is Some(Region(r)) {
      Some(r)
    } else {
      None
    },
    machine: if self.region is Some(Machine(m)) {
      Some(m)
    } else {
      None
    },
    read_only: self.read_only,
  }
}

///|
/// The site in a judge's browser. `deal` is as in `Site`.
pub fn Setup::site(
  self : Setup,
  db : @db.Db,
  deal : (Int32) -> Array[Int32],
) -> Site {
  {
    db,
    name: self.name,
    root: self.root,
    assets: self.assets,
    locale: self.locale,
    logo: self.logo,
    head: self.head,
    papersize: self.papersize,
    cable: self.cable,
    region: match (self.region, self.machine) {
      (Some(r), _) => Some(Region(r))
      (_, Some(m)) => Some(Machine(m))
      _ => None
    },
    deal,
    read_only: self.read_only,
    storage: None,
    seal: None,
    new_key: () => "",
    auth: None,
    index: None,
    other: None,
    maps: {},
    demo: None,
    campfire: None,
    creates: false,
    started: "",
    report: why => println(why),
    offline: true,
    cloud: None,
    host: None,
  }
}

///|
/// The files the browser's half is made of, from public/offline.
let offline_files : Map[String, String] = {
  "worker.js": "text/javascript",
  "page.js": "text/javascript",
  "offline.js": "text/javascript",
  "sqlite3.mjs": "text/javascript",
  "sqlite3-build.mjs": "text/javascript",
  "sqlite3.wasm": "application/wasm",
}

///|
fn Site::offline_file(self : Site, name : String) -> Answer raise {
  guard offline_files.get(name) is Some(kind) else { raise NotFound }
  let response = @web.Response::file("public/offline/\{name}", kind)
  {
    response: response
    .with_header("Cache-Control", "no-cache")
    // The worker is for the judge's own pages, which aren't under its own address.
    .with_header("Service-Worker-Allowed", "\{self.root}/"),
    broadcasts: [],
  }
}

///|
/// A short name for some text, which changes when it does (FNV-1a).
fn digest(text : String) -> String {
  let mut h = 0xcbf29ce484222325UL
  for c in text {
    h = (h ^ c.to_int().to_int64().reinterpret_as_uint64()) * 0x100000001b3UL
  }
  h.to_string(radix=16)
}

///|
/// Which state of the database a copy is of. SQLite's data_version counts what others have
/// saved, and total_changes what this program has.
fn Site::version(self : Site) -> String raise {
  let others = self.db.count("PRAGMA data_version", [])
  let ours = self.db.count("SELECT total_changes()", [])
  "\"\{self.started}-\{others}-\{ours}\""
}

///|
/// The tables a judge's browser starts from. One that has them already is told so.
fn Site::offline_data(self : Site, request : @web.Request) -> Answer raise {
  let version = self.version()
  let response = if request.header("if-none-match") == Some(version) {
    @web.Response::text("", status=304)
  } else {
    let store : @scoring.Store = { db: self.db, }
    @web.Response::json(store.snapshot())
  }
  {
    response: response
    .with_header("Cache-Control", "no-store")
    .with_header("ETag", version)
    .with_header("X-Setup", digest(Json(self.setup()).stringify())),
    broadcasts: [],
  }
}

///|
/// What a judge changed in their own browser.
fn Site::offline_changes(
  self : Site,
  judge : String,
  request : @web.Request,
) -> Answer raise {
  let id = @web.cast_int(judge).unwrap_or(0)
  let body = (Some(@json.parse(@utf8.decode(request.body))) catch { _ => None }).unwrap_or(
    Json::null(),
  )
  let person : @rows.Person? = @rows.by_id(self.db, id)
  let problem = if id > 0 && person is Some(_) {
    changes_problem(body)
  } else {
    Some("there's no judge \{id}")
  }
  if problem is Some(why) {
    let answer = refused(why, 422)
    return {
      ..answer,
      response: answer.response.with_header("Cache-Control", "no-store"),
    }
  }
  let store : @scoring.Store = { db: self.db, }
  let done = store.apply_offline_changes(id, @scoring.changes_of(body))
  let result : Json = {
    "changed": done.count,
    "conflicts": done.conflicts.map(c => {
      let conflict : Json = {
        "id": Json::number(c.id.to_double()),
        "reason": match c.reason {
          Changed => "changed"
          Deleted => "deleted"
        },
      }
      conflict
    }),
  }
  {
    response: @web.Response::json(result.stringify()).with_header(
      "Cache-Control", "no-store",
    ),
    broadcasts: if done.told {
      [self.score_update()]
    } else {
      []
    },
  }
}

///|
/// Why `body` isn't changes as the browser writes them, or None: showcase's checks, word for word.
fn changes_problem(body : Json) -> String? {
  guard body is Object(body) else {
    return Some("the body isn't a JSON object")
  }
  let kind = (
    of : Map[String, Json],
    key : String,
    integer : Bool,
    required : Bool,
    at : String,
  ) => {
    match of.get(key) {
      None => if required { Some("\{at} is missing") } else { None }
      Some(Null) => None
      Some(v) =>
        if integer && !is_integer(v) {
          Some("\{at} isn't an integer or null")
        } else if !integer && !(v is String(_)) {
          Some("\{at} isn't a string or null")
        } else {
          None
        }
    }
  }
  match body.get("scores") {
    None | Some(Null) => ()
    Some(Array(scores)) =>
      for i, change in scores {
        let at = "scores[\{i}]"
        guard change is Object(change) else {
          return Some("\{at} isn't an object")
        }
        for
          field in [
            ("id", true, false),
            ("local_id", true, false),
            ("base_updated_at", false, false),
            ("heat_id", true, true),
            ("slot", true, true),
            ("person_id", true, true),
            ("value", false, true),
            ("good", false, true),
            ("bad", false, true),
            ("comments", false, true),
          ] {
          let (key, integer, required) = field
          if kind(change, key, integer, required, "\{at}.\{key}")
            is Some(problem) {
            return Some(problem)
          }
        }
        if change.get("heat_id") is Some(Number(heat, ..)) &&
          heat < 0 &&
          change.get("person_id") is Some(Null) {
          return Some("\{at}.person_id is needed for a category score")
        }
      }
    _ => return Some("scores isn't a list")
  }
  match body.get("cleared") {
    None | Some(Null) => ()
    Some(Array(cleared)) =>
      for i, change in cleared {
        let at = "cleared[\{i}]"
        guard change is Object(change) else {
          return Some("\{at} isn't an object")
        }
        guard change.get("id") is Some(id) && is_integer(id) else {
          return Some("\{at}.id isn't an integer")
        }
        if kind(
            change,
            "base_updated_at",
            false,
            false,
            "\{at}.base_updated_at",
          )
          is Some(problem) {
          return Some(problem)
        }
      }
    _ => return Some("cleared isn't a list")
  }
  match body.get("settings") {
    None | Some(Null) => None
    Some(Object(settings)) => {
      for key in ["sort", "show_assignments"] {
        if kind(settings, key, false, true, "settings.\{key}") is Some(problem) {
          return Some(problem)
        }
      }
      None
    }
    _ => Some("settings isn't an object")
  }
}

///|
fn is_integer(v : Json) -> Bool {
  v is Number(n, ..) && n == n.floor() && n.abs() < 9.2e18
}

///|
/// Where a judge sets their browser up to score without a network, or stops.
fn Site::offline_setup(self : Site, page : Page, id : Int64) -> Page raise {
  let judge : @rows.Person = find(self.db, id)
  page.showing(offline_setup(self, judge))
}
