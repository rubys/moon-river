// Many events from one program: each request is for the event its path names, and sees only that event's
// database. The index says which events there are. Databases are copied here from a folder, or from the cloud,
// when they're first asked for, and what's saved goes into the copy and nowhere else.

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
/// The events, by path: 2025/boston, or 2025/boston/spring where a studio has several or gives its one a name.
fn listed(index : @db.Db) -> Map[String, Listed] raise {
  let rows = index.query(
    "SELECT s.year, l.key, s.key, l.name, l.locale, l.logo, (SELECT count(*) FROM showcases o JOIN locations m ON m.id = o.location_id WHERE o.year = s.year AND m.key = l.key) FROM showcases s JOIN locations l ON l.id = s.location_id ORDER BY s.year, l.key, s.\"order\"",
    [],
  )
  let events : Map[String, Listed] = Map([])
  let names : Map[String, String] = Map([])
  for row in rows {
    guard row
      is [
        Integer(year),
        Text(place),
        Text(key),
        Text(owner),
        locale,
        logo,
        count,
      ] else {
      continue
    }
    let path = if key == "showcase" && count is Integer(1) {
      "\{year}/\{place}"
    } else {
      "\{year}/\{place}/\{key}"
    }
    let name = path.replace_all(old="/", new="-")
    // The name becomes a file's, and two events can't share one.
    guard name
      .iter()
      .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_')) else {
      println("\{path} left out: its name can't be a file's")
      continue
    }
    if names.get(name) is Some(other) {
      fail("\{path} and \{other} would have the same database, \{name}")
    }
    names[name] = path
    let or = (value : @db.Value, usual) => {
      match value {
        Text(text) if text != "" => text
        _ => usual
      }
    }
    events[path] = {
      name,
      owner,
      locale: or(locale, "en_US").replace_all(old="-", new="_"),
      logo: or(logo, "arthur-murray-logo.gif"),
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
        let (response, data) = @http.get(sign("GET", "db/\{name}.sqlite3"))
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
/// Copies the index, from which everything else is known.
async fn Source::fetch_index(self : Source, volume : String) -> Unit {
  @fs.mkdir(volume, recursive=true, allow_exist=true)
  if self is Folder(folder) && @fs.realpath(folder) == @fs.realpath(volume) {
    fail(
      "RAILS_DB_VOLUME is where the events come from: it has to be another folder, for copies",
    )
  }
  self.fetch("index", volume)
}

///|
/// The index's events. Passwords come from it too, as showcase's htpasswd does.
async fn Events::new(
  common : @app.Site,
  from : Source,
  index : @db.Db,
  volume : String,
) -> Events {
  let passwords = index
    .query("SELECT password FROM users WHERE password IS NOT NULL", [])
    .filter_map(row => if row is [Text(line)] { Some(line) } else { None })
  @fs.write_file(
    "\{volume}/htpasswd",
    @utf8.encode(passwords.join("\n") + "\n"),
    permission=0o600,
  )
  {
    common,
    listed: listed(index),
    from,
    volume,
    open: Map([]),
    opening: Map([]),
    most: env("EVENTS_OPEN").bind(@web.cast_int).unwrap_or(100).to_int(),
    asked: 0,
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
  for n in [2, 3] {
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
        self.open[path] = event
        event
      }
    }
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
  self.from.fetch(event.name, self.volume)
  let db = @native.open("\{self.volume}/\{event.name}.sqlite3")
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
    auth: self.common.auth.map(auth => { ..auth, owner: event.owner, }),
  }
  { site, users: 0, last: 0, }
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

///|
/// Held while a line is printed: two at once would end the program, and every event with it.
let saying : @async.Mutex = @async.Mutex()

///|
/// Prints a line now. `println` keeps what goes to a pipe, such as a log, until there's a lot of it.
async fn say(line : String) -> Unit {
  saying.acquire()
  defer saying.release()
  @stdio.stdout.write("\{line}\n")
}
