// Many events from one program: each request is for the event its path names, and sees only that event's
// database. The index says which events there are. A folder's databases are used where they are, or copied to another
// folder when they're first asked for; those in the cloud are always copied. What's saved goes no further than that.

///|
/// An event the index lists, with what showcase's configuration would have for it.
priv struct Listed {
  /// Its database's name, such as 2025-boston.
  name : String
  owner : String
  locale : String
  logo : String
}

///|
/// The events, by path.
fn listed(index : @db.Db) -> Map[String, Listed] raise {
  let events : Map[String, Listed] = Map([])
  let names : Map[String, String] = Map([])
  for event in @app.events_in(index) {
    let path = event.path
    let name = path.replace_all(old="/", new="-")
    // The name becomes a file's, and two events can't share one.
    guard name
      .iter()
      .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_')) else {
      note("WARN", "\{path} left out: its name can't be a file's")
      continue
    }
    if names.get(name) is Some(other) {
      fail("\{path} and \{other} would have the same database, \{name}")
    }
    names[name] = path
    events[path] = {
      name,
      owner: event.place.name,
      locale: event.place.locale
      .unwrap_or("en_US")
      .replace_all(old="-", new="_"),
      logo: event.place.logo.unwrap_or("arthur-murray-logo.gif"),
    }
  }
  events
}

///|
/// An event whose database is open.
priv struct Opened {
  site : @app.Site
  /// How many requests are using it now. It's not closed while there are any.
  mut users : Int32
  /// When it was last asked for, counting requests.
  mut last : Int64
  /// If it's sent home, how that is going, and how many changes SQLite had counted when that was last looked at.
  due : Due?
  mut changes : Int64
  /// Whether it can only be looked at.
  mut shut : Bool
}

///|
/// What the demo starts from, which bin/assets makes as showcase does: dances and settings, and nobody in it.
const DEMO = "public/demo.db"

///|
/// The demo, which anyone may change. It starts afresh when nobody has asked for it for a while.
priv struct Demo {
  /// Its copy, which is never among the events.
  file : String
  /// How long that is, in milliseconds.
  idle : Int64
  mut last : Int64
  /// Whether to start afresh when it's next opened.
  mut fresh : Bool
}

///|
priv struct Events {
  /// What all the events have in common.
  common : @app.Site
  listed : Map[String, Listed]
  /// Where databases come from.
  from : Source
  /// Where the copies are.
  volume : String
  open : Map[String, Opened]
  /// Held while an event is copied and opened, so that it's done once.
  opening : Map[String, @async.Mutex]
  /// How many to keep open.
  most : Int32
  mut asked : Int64
  demo : Demo?
  /// Where changes are sent, if this has events of its own.
  home : Home?
  /// The top of a page of those, which don't say that they're a trial.
  head : String
}

///|
priv enum Source {
  Folder(String)
  /// Signs an address there.
  Cloud((String, String) -> String)
}

///|
/// There's no such database where they come from.
priv suberror Missing {
  Missing(String)
}

///|
/// Copies a database here, unless it's here already. It has another name until all of it has come.
async fn Source::fetch(self : Source, name : String, volume : String) -> Unit {
  let file = "\{volume}/\{name}.sqlite3"
  if @fs.exists(file) {
    return
  }
  let started = @env.now()
  let bytes = match self {
    Folder(folder) => {
      let from = "\{folder}/\{name}.sqlite3"
      if !@fs.exists(from) {
        raise Missing(name)
      }
      // What Rails saved last may still be beside the file. SQLite puts it in when the copy is opened.
      if @fs.exists("\{from}-wal") {
        @fs.write_file(
          "\{file}-wal",
          @fs.read_file("\{from}-wal").binary(),
          permission=0o600,
        )
      }
      @fs.read_file(from).binary()
    }
    Cloud(sign) =>
      @async.with_timeout(30000, () => {
        let (response, data) = @http.get(
          sign("GET", "db/\{name}.sqlite3"),
          headers=strictly({}),
        )
        match response.code {
          200 => data.binary()
          404 => raise Missing(name)
          code => fail("\{name}: the cloud answered \{code}")
        }
      })
  }
  if !bytes.has_prefix(b"SQLite format 3\x00") {
    fail("\{name} isn't a database")
  }
  @fs.write_file("\{file}.part", bytes, permission=0o600)
  @fs.rename("\{file}.part", file, replace=true)
  say("fetched \{name}: \{bytes.length()} bytes, \{@env.now() - started} ms")
}

///|
/// Copies the index, from which everything else is known: at every start, as it says who may sign in. If the cloud can't be
/// reached, the one that's here from before has to do.
async fn Source::fetch_index(self : Source, volume : String) -> Unit {
  @fs.mkdir(volume, recursive=true, allow_exist=true)
  let file = "\{volume}/index.sqlite3"
  guard self is Cloud(_) && @fs.exists(file) else {
    self.fetch("index", volume)
    return
  }
  let new = "\{volume}/new"
  @fs.mkdir(new, recursive=true, allow_exist=true)
  if @fs.exists("\{new}/index.sqlite3") {
    @fs.remove("\{new}/index.sqlite3")
  }
  self.fetch("index", new) catch {
    e if @async.is_being_cancelled() => raise e
    e => {
      note(
        "ERROR",
        "the index can't be fetched, so this goes on with the one from before, and with who could sign in then: \{e}",
      )
      return
    }
  }
  // What SQLite kept beside the old one isn't for the new one.
  for beside in ["-wal", "-shm"] {
    if @fs.exists("\{file}\{beside}") {
      @fs.remove("\{file}\{beside}")
    }
  }
  @fs.rename("\{new}/index.sqlite3", file, replace=true)
}

///|
/// Who can sign in, for login.mbt: all of it at once, as someone may be signing in.
async fn write_passwords(index : @db.Db, volume : String) -> Unit {
  let passwords = index
    .query("SELECT password FROM users WHERE password IS NOT NULL", [])
    .filter_map(row => if row is [Text(line)] { Some(line) } else { None })
  let file = "\{volume}/htpasswd"
  @fs.write_file(
    "\{file}.part",
    @utf8.encode(passwords.join("\n") + "\n"),
    permission=0o600,
  )
  @fs.rename("\{file}.part", file, replace=true)
}

///|
/// The index's events. Passwords come from it too, as showcase's htpasswd does.
async fn Events::new(
  common : @app.Site,
  from : Source,
  index : @db.Db,
  volume : String,
  home~ : Home?,
  head~ : String,
) -> Events {
  // A folder that's used as it is has its own. Otherwise it's as the index has it now, whatever was here before.
  if !(from is Folder(folder) && folder == volume) ||
    !@fs.exists("\{volume}/htpasswd") {
    write_passwords(index, volume)
  }
  let events = listed(index)
  let demo : Demo? = if common.demo is Some(_) {
    // An event's path has a year in it, so none can be here.
    events["demo"] = {
      name: "demo",
      owner: "Demo",
      locale: "en_US",
      logo: "intertwingly.png",
    }
    // Beside the copies, or, if there are none, apart from what's the events' own.
    let place = if from is Folder(folder) && folder == volume {
      @fs.tmpdir(prefix="moon-river-demo-")
    } else {
      @fs.mkdir("\{volume}/demo", allow_exist=true)
      "\{volume}/demo"
    }
    Some({
      file: "\{place}/demo.sqlite3",
      idle: env("DEMO_IDLE").bind(@web.cast_int).unwrap_or(3_600_000),
      last: 0,
      fresh: true,
    })
  } else {
    None
  }
  {
    common,
    listed: events,
    from,
    volume,
    open: Map([]),
    opening: Map([]),
    most: env("EVENTS_OPEN").bind(@web.cast_int).unwrap_or(100).to_int(),
    asked: 0,
    demo,
    home,
    head,
  }
}

///|
/// The path of the event that a request is for. Only what's in the index can come out of this.
fn Events::path_of(self : Events, path : String) -> String? {
  guard path.strip_prefix(self.common.assets) is Some(rest) &&
    rest.strip_prefix("/") is Some(rest) else {
    return None
  }
  let parts = rest.split("/").to_array()
  // (The demo has one part.)
  for n in [1, 2, 3] {
    if parts.length() >= n {
      let scope = parts[:n].iter().map(p => p.to_owned()).collect().join("/")
      if self.listed.contains(scope) {
        return Some(scope)
      }
    }
  }
  None
}

///|
/// The event at `path`, opened if it wasn't. The caller says when it's done with it, by `done`.
async fn Events::enter(self : Events, path : String) -> Opened {
  if path == "demo" && self.demo is Some(demo) {
    let now = @async.now()
    // (Until it's been asked for there's nothing to discard.)
    if now - demo.last > demo.idle &&
      (match self.open.get(path) {
        Some(event) => event.users == 0
        None => true
      }) {
      if self.open.get(path) is Some(event) {
        self.open.remove(path)
        event.site.db.sql.close()
      }
      demo.fresh = true
    }
    demo.last = now
  }
  self.look_out(path)
  let found = if self.open.get(path) is Some(event) {
    event
  } else {
    let mutex = match self.opening.get(path) {
      Some(mutex) => mutex
      None => {
        let mutex = @async.Mutex()
        self.opening[path] = mutex
        mutex
      }
    }
    mutex.acquire()
    defer mutex.release()
    // Another request may have opened it meanwhile.
    match self.open.get(path) {
      Some(event) => event
      None => {
        let event = self.open_event(path)
        // Who has it may have changed while it was copied, and the copy with it.
        if self.home is Some(home) &&
          event.due is Some(due) &&
          !(home.act(due.name) is Some(Open | Close | Wait) &&
          home.dues.get(due.name) is Some(now) &&
          physical_equal(now, due)) {
          event.site.db.sql.close()
          raise Soon
        }
        self.open[path] = event
        event
      }
    }
  }
  if self.home is Some(home) && found.due is Some(due) {
    // (What someone is changing already may be finished. It's shut after that.)
    found.shut_if(!(home.act(due.name) is Some(Open)) && due.writing == 0)
  }
  // Nothing waits between here and the caller, so it can't be closed first.
  self.asked += 1
  found.last = self.asked
  found.users += 1
  self.close_some()
  found
}

///|
async fn Events::open_event(self : Events, path : String) -> Opened {
  let event = self.listed[path]
  if path == "demo" && self.demo is Some(demo) {
    return self.open_demo(demo, event)
  }
  let due = if self.home is Some(home) && home.has(event.name) {
    Some(home.fetch(event.name))
  } else {
    self.from.fetch(event.name, self.volume)
    None
  }
  let db = open_database("\{self.volume}/\{event.name}.sqlite3")
  errdefer db.sql.close()
  if db.count("SELECT count(*) FROM events", []) == 0 {
    fail("\{event.name} has no event in it")
  }
  let logo = if @fs.exists("public/\{event.logo}") {
    event.logo
  } else {
    self.common.logo
  }
  let site : @app.Site = {
    ..self.common,
    db,
    name: event.name,
    root: "\{self.common.assets}/\{path}",
    locale: event.locale,
    logo,
    head: if due is Some(_) {
      self.head
    } else {
      self.common.head
    },
    auth: self.common.auth.map(auth => { ..auth, owner: event.owner, }),
  }
  { site, users: 0, last: 0, due, changes: total(db), shut: false, }
}

///|
async fn Events::open_demo(
  self : Events,
  demo : Demo,
  event : Listed,
) -> Opened {
  if demo.fresh {
    let bytes = @fs.read_file(DEMO).binary()
    @fs.write_file("\{demo.file}.part", bytes, permission=0o600)
    @fs.rename("\{demo.file}.part", demo.file, replace=true)
    demo.fresh = false
    say("the demo starts afresh")
  }
  let site : @app.Site = {
    ..self.common,
    db: open_database(demo.file),
    name: event.name,
    root: "\{self.common.assets}/demo",
    locale: event.locale,
    logo: event.logo,
    // It asks for no password, whether or not the events do.
    auth: self.common.index.map(index => {
      ({ owner: event.owner, known: Index(index), } : @app.Auth)
    }),
    index: None,
    campfire: None,
    creates: false,
    // Anyone could fill the disk, or have their files among those of the events.
    storage: None,
    cloud: None,
  }
  { site, users: 0, last: 0, due: None, changes: 0, shut: false, }
}

///|
/// How many rows have been changed through this connection.
fn total(db : @db.Db) -> Int64 raise {
  db.count("SELECT total_changes()", [])
}

///|
/// Looks whether the event has changed since this last looked, for it to be sent home.
fn Events::look(self : Events, event : Opened) -> Unit {
  if self.home is Some(home) && event.due is Some(due) {
    // (If that can't be asked, say that it has.)
    let now = total(event.site.db) catch { _ => event.changes + 1 }
    home.after(due, now != event.changes)
    event.changes = now
  }
}

///|
fn Opened::done(self : Opened) -> Unit {
  self.users -= 1
}

///|
/// Closes those that were asked for longest ago, if too many are open. Their copies stay.
fn Events::close_some(self : Events) -> Unit {
  while self.open.length() > self.most {
    let mut oldest : (String, Opened)? = None
    for path, event in self.open {
      if event.users == 0 &&
        (match oldest {
          Some((_, other)) => event.last < other.last
          None => true
        }) {
        oldest = Some((path, event))
      }
    }
    guard oldest is Some((path, event)) else { return }
    self.open.remove(path)
    event.site.db.sql.close()
  }
}
