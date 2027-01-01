// `moon-river --admin`: the admin's machine, which decides which host has an event, and is asked by them (moves.mbt).
// What can be decided, and what a host's report changes, moving/ says. This keeps it, and tells.
//
// Everything but /health needs a key. ADMIN_KEY is for everything: bin/move is how a person asks for a move. Machines that
// are elsewhere have keys that are made from it (bin/key), each only for what that one asks: a host for its own news and
// reports, and the front (front/) for where events are, and to have people's own pages here (resets.mbt).

///|
priv struct Decider {
  db : @db.Db
  key : String
  cloud : @cloud.Cloud
  /// The hosts there are, and their addresses.
  hosts : Map[String, String]
  /// Those on Cloudflare, where nothing can wait for news: they're told that there is some.
  stirred : Array[String]
  said : Map[String, @moving.Said]
  /// Where each event is in addresses, by its name: 2027/boston.
  paths : Map[String, String]
  mut version : Int32
  /// Since when each event that's being moved is.
  began : Map[String, Int64]
  /// When each host last asked.
  heard : Map[String, Int64]
  /// Copies that came after the event was taken from their host by force. A person has to look.
  late : Map[String, String]
  ready : @cond_var.Cond
  /// The number of the last password that was changed here.
  mut people : Int32
  volume : String
  /// How long a move may take before it's a problem, and how often to look for late copies.
  slow : Int64
  again : Int64
  mailer : Mailer?
  /// How long until someone is sent another link (resets.mbt).
  pause : Int64
  /// For the pages about all events, and which those are now (pages.mbt).
  common : @app.Site
  made_with : String
  mut pages : String
  /// Which index this has (`digest_of`), for hosts to know if theirs is another.
  mut index : String
  /// The host where new events start, if they can be made here.
  new_on : String?
}

///|
async fn Decider::new(volume : String) -> Decider {
  guard env("ADMIN_KEY") is Some(key) && key.length() >= 16 else {
    fail("ADMIN_KEY isn't set, or is shorter than 16 letters")
  }
  guard cloud() is Some(cloud) else {
    fail("there's no key to the cloud: see AWS_ACCESS_KEY_ID")
  }
  // The index as it is now. It's only read, for its events and hosts.
  @fs.mkdir(volume, recursive=true, allow_exist=true)
  Source::Cloud(signer(cloud)).fetch_index(volume)
  let index = open_database("\{volume}/index.sqlite3")
  defer index.sql.close()
  let hosts : Map[String, String] = Map([])
  let owners : Map[String, String] = Map([])
  let stirred = []
  for
    row in index.query(
      "SELECT key, address, kind FROM hosts WHERE app = 'moon-river'",
      [],
    ) {
    guard row is [Text(host), address, kind] else { continue }
    guard host != "" &&
      host.iter().all(c => c is ('a'..<='z' | '0'..<='9' | '-')) else {
      fail("a host's name goes into addresses, and \{host} can't")
    }
    hosts[host] = match address {
      Text(at) if at.contains("://") => at
      Text(at) if at != "" => "https://\{at}"
      _ => ""
    }
    if kind is Text("cloudflare") && hosts[host] != "" {
      stirred.push(host)
    }
    for name in @app.events_on(index, host).unwrap_or([]) {
      owners[name] = host
    }
  }
  let db = open_database("\{volume}/moving.sqlite3")
  for
    sql in [
      "CREATE TABLE IF NOT EXISTS decisions (version INTEGER PRIMARY KEY, name TEXT NOT NULL, said TEXT NOT NULL, why TEXT NOT NULL, at INTEGER NOT NULL)",
      "CREATE INDEX IF NOT EXISTS decisions_name ON decisions (name, version)", "CREATE TABLE IF NOT EXISTS forced (name TEXT NOT NULL, turn TEXT NOT NULL, n INTEGER NOT NULL, PRIMARY KEY (name, turn))",
      "CREATE TABLE IF NOT EXISTS passwords (n INTEGER PRIMARY KEY, userid TEXT NOT NULL UNIQUE, line TEXT NOT NULL, sent INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS created (name TEXT PRIMARY KEY, path TEXT NOT NULL, year INTEGER NOT NULL, location INTEGER NOT NULL, key TEXT NOT NULL, title TEXT NOT NULL, date TEXT NOT NULL, host TEXT NOT NULL, by TEXT NOT NULL, at INTEGER NOT NULL, made INTEGER NOT NULL, sent INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS invited (userid TEXT PRIMARY KEY, name TEXT NOT NULL, line TEXT NOT NULL, studio TEXT NOT NULL, by TEXT NOT NULL, at INTEGER NOT NULL, sent INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS invitations (hash TEXT PRIMARY KEY, userid TEXT NOT NULL, link TEXT NOT NULL, at INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS access (n INTEGER PRIMARY KEY AUTOINCREMENT, userid TEXT NOT NULL, studio TEXT NOT NULL, may INTEGER NOT NULL, by TEXT NOT NULL, at INTEGER NOT NULL, sent INTEGER NOT NULL, UNIQUE (userid, studio))",
      "CREATE TABLE IF NOT EXISTS resets (hash TEXT PRIMARY KEY, userid TEXT NOT NULL, link TEXT NOT NULL, at INTEGER NOT NULL)",
    ] {
    db.exec(sql, [])
  }
  // Those that reached the index are as it has them now, as something else may have changed them since.
  for row in db.query("SELECT userid FROM passwords WHERE sent = 1", []) {
    guard row is [Text(name)] else { continue }
    let line = match
      index.query("SELECT password FROM users WHERE userid = ?", [Text(name)]) {
      [[Text(line)], ..] => line
      _ => ""
    }
    db.exec("UPDATE passwords SET line = ? WHERE userid = ?", [
      Text(line),
      Text(name),
    ])
  }
  // (It stays open, unlike the one above.)
  let new_on = env("NEW_EVENTS_ON")
  if new_on is Some(host) && !hosts.contains(host) {
    fail("NEW_EVENTS_ON is \{host}, and the index has no such host")
  }
  let common = {
    ..common_site(open_database("\{volume}/index.sqlite3"), None),
    creates: new_on is Some(_),
  }
  let made_with = made_with(common)
  let decider : Decider = {
    common,
    made_with,
    new_on,
    index: digest_of(common.db),
    pages: pages_of(common.db, made_with),
    db,
    volume,
    people: db.count("SELECT coalesce(max(n), 0) FROM passwords", []).to_int(),
    key,
    cloud,
    hosts,
    stirred,
    said: Map([]),
    paths: Map([]),
    version: db
    .count("SELECT coalesce(max(version), 0) FROM decisions", [])
    .to_int(),
    began: Map([]),
    heard: Map([]),
    late: Map([]),
    ready: Cond(),
    slow: milliseconds("MOVE_LATE_AFTER", 300_000),
    again: milliseconds("LOOK_AGAIN_AFTER", 60_000),
    mailer: mailer(),
    pause: milliseconds("LINK_AGAIN_AFTER", PAUSE),
  }
  for
    row in db.query(
      "SELECT said FROM decisions d WHERE version = (SELECT max(version) FROM decisions WHERE name = d.name)",
      [],
    ) {
    guard row is [Text(text)] else { continue }
    let said : @moving.Said = @json.from_json(@json.parse(text))
    decider.said[said.name] = said
    if said.to != "" {
      decider.began[said.name] = db.count(
        "SELECT at FROM decisions WHERE version = ?",
        [@db.int(said.next.to_int64())],
      )
    }
  }
  // Those that are new in the index. For the others, what's decided here counts.
  db.transaction(() => {
    for event in @app.events_in(index) {
      let name = event.path.replace_all(old="/", new="-")
      decider.paths[name] = event.path
      if !decider.said.contains(name) {
        decider.version += 1
        decider.keep(
          {
            ..@moving.start(
              name,
              owners.get(name).unwrap_or(""),
              "db/\{name}.sqlite3",
            ),
            version: decider.version,
          },
          "it's in the index",
        )
      }
    }
  })
  decider.put_back()
  decider
}

///|
/// What was changed of people, and isn't in the cloud's index yet, counts here all the same.
fn Decider::put_back(self : Decider) -> Unit raise {
  self.changed().put_in(self.common.db)
  for
    row in self.db.query("SELECT line, userid FROM passwords WHERE sent = 0", []) {
    self.common.db.exec("UPDATE users SET password = ? WHERE userid = ?", row)
  }
}

///|
fn Decider::keep(
  self : Decider,
  said : @moving.Said,
  why : String,
) -> Unit raise {
  self.db.exec("INSERT INTO decisions VALUES (?, ?, ?, ?, ?)", [
    @db.int(said.version.to_int64()),
    Text(said.name),
    Text(ToJson::to_json(said).stringify()),
    Text(why),
    @db.int(clock()),
  ])
  self.said[said.name] = said
}

///|
/// Decides something: it's kept before anyone's told. `f` is given the number of the decision.
fn Decider::decide(
  self : Decider,
  before : @moving.Said,
  why : String,
  f : (Int32) -> @moving.Said? raise,
) -> Bool raise {
  guard f(self.version + 1) is Some(said) else { return false }
  self.db.transaction(() => {
    if before.forced && said.turn != before.turn {
      // What the old host had and nobody else did may still come.
      let folder = @cloud.folder(said.name, before.folder())
      let n = match said.from.strip_prefix(folder) {
        Some(rest) =>
          @web.cast_int(@web.cut(rest.to_owned(), ".").0).unwrap_or(0)
        None => 0
      }
      self.db.exec("INSERT INTO forced VALUES (?, ?, ?)", [
        Text(said.name),
        Text(before.folder()),
        @db.int(n),
      ])
    }
    self.keep(said, why)
  }) catch {
    e => {
      self.said[before.name] = before
      raise e
    }
  }
  self.version = said.version
  if said.to == "" {
    self.began.remove(said.name)
  } else if before.to == "" {
    self.began[said.name] = clock()
  }
  say(
    "decision \{said.version}, \{said.name}: \{said.folder()} has it\{if said.to == "" { "" } else { ", and it's moving to \{said.to}" }} (\{why})",
  )
  self.ready.broadcast()
  true
}

///|
fn Decider::told(
  self : Decider,
  after : Int32,
  people : Int32?,
  index : String?,
) -> Told raise {
  {
    index: if index is Some(index) && index != self.index {
      Some(self.index)
    } else {
      None
    },
    people: match people {
      Some(people) if people != self.people =>
        Some({
          n: self.people,
          lines: self.db
          .query("SELECT userid, line FROM passwords WHERE n > ? ORDER BY n", [
            @db.int(people.to_int64()),
          ])
          .filter_map(row => {
            if row is [Text(name), Text(line)] {
              Some((name, line))
            } else {
              None
            }
          }),
        })
      _ => None
    },
    version: self.version,
    addresses: self.hosts,
    events: self.said.values().filter(said => said.version > after).collect(),
  }
}

///|
/// What a host asks: what was decided after a decision that it knows. If there's nothing it waits, for `wait` milliseconds at most.
async fn Decider::hosts(
  self : Decider,
  host : String,
  after : Int32,
  wait : Int32,
  people : Int32?,
  index : String?,
) -> Told {
  let end = @async.now() + wait.to_int64()
  for ;; {
    self.heard[host] = clock()
    let left = end - @async.now()
    if self.version != after ||
      left <= 0 ||
      (people is Some(people) && people != self.people) ||
      (index is Some(index) && index != self.index) {
      return self.told(after, people, index)
    }
    @async.with_timeout(left.to_int(), () => self.ready.wait()) catch {
      e if @async.is_being_cancelled() => raise e
      _ => ()
    }
  }
}

///|
/// Tells hosts that can't wait for news that there is some, for as long as this runs. They ask by themselves each minute too, so
/// that nothing's lost if this fails.
async fn Decider::stir(self : Decider) -> Unit {
  guard !self.stirred.is_empty() else { return }
  let mut told = (-1, -1, "")
  for ;; {
    if told == (self.version, self.people, self.index) {
      self.ready.wait()
      continue
    }
    told = (self.version, self.people, self.index)
    for host in self.stirred {
      let at = self.hosts[host].trim_end(chars="/")
      try {
        let (response, _) = @async.with_timeout(10_000, () => {
          @http.post("\{at}/_moon/stir", "", headers={
            "Authorization": "Bearer \{self.key_of("host \{host}")}",
          })
        })
        if response.code >= 300 {
          fail("it answered \{response.code}")
        }
      } catch {
        e if @async.is_being_cancelled() => raise e
        e => note("WARN", "\{host} wasn't told that there's news: \{e}")
      }
    }
  }
}

///|
/// Whether the index has someone by this name, who could be in a password file.
fn Decider::knows(self : Decider, name : String) -> Bool raise {
  let index = open_database("\{self.volume}/index.sqlite3")
  defer index.sql.close()
  name != "" &&
  !name.has_prefix("-") &&
  name.iter().all(c => c >= ' ' && c != ':' && c != '\u{7f}') &&
  index.count("SELECT count(*) FROM users WHERE userid = ?", [Text(name)]) == 1
}

///|
fn salt() -> String {
  let letters = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ".to_array()
  String::from_array(Array::makei(8, _ => letters[random.int(limit=62)]))
}

///|
/// Someone has a new password: `line` is what `htpasswd` writes for it. It's on this disk before anyone's told.
fn Decider::set_password(
  self : Decider,
  userid : String,
  line : String,
) -> Unit raise {
  let n = self.people + 1
  self.db.exec("INSERT OR REPLACE INTO passwords VALUES (?, ?, ?, 0)", [
    @db.int(n.to_int64()),
    Text(userid),
    Text(line),
  ])
  self.people = n
  self.common.db.exec("UPDATE users SET password = ? WHERE userid = ?", [
    Text(line),
    Text(userid),
  ])
  self.ready.broadcast()
}

///|
/// Puts what was changed here in the index in the cloud: passwords, and events that were made, for as long as this runs. It's the
/// index as it is there now that they're put in, as something else may have changed it. What's in it then, this has too.
async fn Decider::publish(self : Decider) -> Unit {
  let source = Source::Cloud(signer(self.cloud))
  let mut failures = 0
  for ;; {
    let last = self.people
    let lines = self.db.query(
      "SELECT userid, line FROM passwords WHERE sent = 0",
      [],
    )
    let events = self.created("sent = 0", [])
    let changed = self.changed()
    if lines.is_empty() && events.is_empty() && changed.is_empty() {
      self.ready.wait()
      continue
    }
    try {
      for event in events {
        if !event.made {
          self.make(event)
        }
      }
      let file = fetch_beside(source, "\{self.volume}/publish")
      let index = open_database(file)
      {
        defer index.sql.close()
        index.transaction(() => {
          changed.put_in(index)
          for row in lines {
            guard row is [name, line] else { continue }
            index.exec(
              "UPDATE users SET password = ?, updated_at = strftime('%Y-%m-%d %H:%M:%f', 'now') WHERE userid = ?",
              [line, name],
            )
          }
          for event in events {
            event.list_in(index)
          }
        })
        ignore(index.query("PRAGMA wal_checkpoint(TRUNCATE)", []))
      }
      let response = @async.with_timeout(30_000, () => {
        put(
          signer(self.cloud)("PUT", "db/index.sqlite3"),
          @fs.read_file(file).binary(),
          {},
        )
      })
      if response.code != 200 {
        fail("the cloud answered \{response.code}")
      }
      self.db.exec("UPDATE passwords SET sent = 1 WHERE n <= ?", [
        @db.int(last.to_int64()),
      ])
      self.sent(changed)
      adopt(self.common.db, file)
      // (As it is in the cloud, which is where hosts have it from: without what was changed here meanwhile.)
      self.index = digest_of(self.common.db)
      self.put_back()
      self.pages = pages_of(self.common.db, self.made_with)
      for event in events {
        self.begin(event)
      }
      self.ready.broadcast()
      say(
        "the index has \{lines.length()} new passwords, \{events.length()} new events, and \{changed.access.length()} changes of who has access",
      )
      failures = 0
    } catch {
      e if @async.is_being_cancelled() => raise e
      e => {
        failures += 1
        note("ERROR", "what was changed isn't in the index yet: \{e}")
        @async.sleep(@cmp.minimum(1000 << @cmp.minimum(failures, 5), 30_000))
      }
    }
  }
}

///|
/// What a person asks for. The answer's text says why, if it can't be.
fn Decider::ask(
  self : Decider,
  name : String,
  what : String,
  asked : Map[String, String],
) -> Unit raise {
  guard self.said.get(name) is Some(said) else {
    raise @moving.Refused("there's no such event")
  }
  let hears = (host : String) => {
    // One that can't wait for news asks each minute.
    let most = if self.stirred.contains(host) { 150_000L } else { 60_000 }
    self.heard.get(host) is Some(at) && clock() - at < most
  }
  match what {
    "move" => {
      let to = asked.get("to").unwrap_or("")
      let forced = asked.get("forced") is Some("1")
      if !self.hosts.contains(to) {
        raise @moving.Refused("there's no such host")
      }
      // Moving it to a host that's away would only close it.
      for host in (if forced { [to] } else { [to, said.owner] }) {
        if host != "" && !hears(host) {
          raise @moving.Refused("\{host} hasn't been heard from")
        }
      }
      ignore(
        self.decide(
          said,
          if forced {
            "asked for, by force"
          } else {
            "asked for"
          },
          version => Some(said.move_to(to, version, forced~)),
        ),
      )
    }
    "force" =>
      ignore(
        self.decide(said, "asked to go on without its host", version => {
          Some(said.force(version))
        }),
      )
    "cancel" =>
      ignore(
        self.decide(said, "cancelled", version => Some(said.cancel(version))),
      )
    // Someone has looked at the late copies.
    "seen" => {
      for turn, copy in self.late {
        if copy.has_prefix("history/\{name}/") {
          let n = @web.cast_int(
            @web.cut(copy[copy.length() - 14:].to_owned(), ".").0,
          ).unwrap_or(0)
          self.db.exec(
            "UPDATE forced SET n = max(n, ?) WHERE name || '/' || turn = ?",
            [@db.int(n), Text(turn)],
          )
        }
      }
      self.late.retain((_, copy) => !copy.has_prefix("history/\{name}/"))
    }
    _ => raise @moving.Refused("there's no such thing to ask")
  }
}

///|
/// Looks for copies that came after an event was taken from their host by force: they may have changes that nobody else has.
async fn Decider::look(self : Decider) -> Unit {
  for ;; {
    @async.sleep(self.again.to_int())
    for row in self.db.query("SELECT name, turn, n FROM forced", []) {
      guard row is [Text(name), Text(turn), n] else { continue }
      let n = n.int().unwrap_or(0)
      let last = newest(self.cloud, name, turn, n.to_int()) catch {
        e if @async.is_being_cancelled() => raise e
        e => {
          note("WARN", "\{name}, \{turn} can't be looked for: \{e}")
          continue
        }
      }
      // Someone may have said meanwhile that they've looked.
      let n = self.db.count(
        "SELECT n FROM forced WHERE name = ? AND turn = ?",
        [Text(name), Text(turn)],
      )
      let copy = @cloud.copy(name, turn, last)
      if last.to_int64() > n && self.late.get("\{name}/\{turn}") != Some(copy) {
        self.late["\{name}/\{turn}"] = copy
        note(
          "ERROR",
          "\{copy} came after the event was taken from its host. It may have changes that aren't in the event: a person has to look",
        )
      }
    }
  }
}

///|
/// Without names, as anyone may ask.
fn Decider::health(self : Decider) -> Map[String, Json] {
  let now = clock()
  let oldest = self.began
    .values()
    .fold(init=0L, (most, at) => @cmp.maximum(most, now - at))
  let health : Map[String, Json] = {
    "ok": Json::boolean(oldest <= self.slow && self.late.is_empty()),
    "events": Json::number(self.said.length().to_double()),
    "moving": Json::number(self.began.length().to_double()),
    "oldest": Json::number((oldest / 1000).to_double()),
    "late": Json::number(self.late.length().to_double()),
  }
  log.health(health)
  health["build"] = Json::string(BUILD)
  health
}

///|
/// For a person: every event, or one.
fn Decider::list(self : Decider, name : String?) -> Json {
  let now = clock()
  {
    "hosts": Json::object(
      self.hosts.map((host, at) => {
        Json::object({
          "address": Json::string(at),
          "has": Json::number(
            self.said
            .values()
            .filter(said => said.owner == host)
            .count()
            .to_double(),
          ),
          // Seconds since it last asked.
          "heard": match self.heard.get(host) {
            Some(at) => Json::number(((now - at) / 1000).to_double())
            None => Json::null()
          },
        })
      }),
    ),
    "events": Json::array(
      self.said
      .values()
      .filter(said => name is None || name == Some(said.name))
      .map(said => ToJson::to_json(said))
      .collect(),
    ),
    "late": Json::array(
      self.late
      .values()
      .filter(copy => {
        match name {
          None => true
          Some(name) => copy.has_prefix("history/\{name}/")
        }
      })
      .map(copy => Json::string(copy))
      .collect(),
    ),
  }
}

///|
/// Whether two are the same, without how long that takes saying where they aren't.
fn same(a : String, b : String) -> Bool {
  let a = @utf8.encode(a)
  let b = @utf8.encode(b)
  let mut differs = a.length() ^ b.length()
  for i in 0..<a.length() {
    differs = differs |
      (a[i].to_int() ^ (if i < b.length() { b[i].to_int() } else { 0 }))
  }
  differs == 0
}

///|
/// Who asks, by the key they have.
priv enum Asker {
  Anything
  Host(String)
  Front
}

///|
/// What bin/key makes for a host or, for `front`, the front.
fn Decider::key_of(self : Decider, what : String) -> String {
  @cloud.hex(@cloud.hmac(@utf8.encode(self.key), @utf8.encode(what)))
}

///|
fn Decider::asker(self : Decider, given : String) -> Asker? {
  if same(given, "Bearer \{self.key}") {
    return Some(Anything)
  }
  if same(given, "Bearer \{self.key_of("front")}") {
    return Some(Front)
  }
  for host, _ in self.hosts {
    if same(given, "Bearer \{self.key_of("host \{host}")}") {
      return Some(Host(host))
    }
  }
  None
}

///|
/// Which host has each event, by its place in addresses, and where the hosts are. If nothing was decided after `after`, only that.
/// And which pages about all of them are the ones now.
fn Decider::where_they_are(self : Decider, after : Int32) -> Json {
  let version = Json::number(self.version.to_double())
  let pages = Json::string(self.pages)
  if self.version == after {
    return { "version": version, "pages": pages }
  }
  let events : Map[String, Json] = Map([])
  for name, path in self.paths {
    if self.said.get(name) is Some(said) && said.owner != "" {
      events[path] = Json::string(said.owner)
    }
  }
  {
    "version": version,
    "pages": pages,
    "hosts": ToJson::to_json(self.hosts),
    "events": Json::object(events),
  }
}

///|
async fn admin_main(address : @socket.Addr) -> Unit {
  guard env("RAILS_DB_VOLUME") is Some(volume) else {
    fail(
      "RAILS_DB_VOLUME isn't set: a folder that stays, for what's decided. Without that nobody would know who has an event",
    )
  }
  // (admin/hand-over)
  if @fs.exists("\{volume}/handed-over") {
    fail(
      "what's in \{volume} was handed over: another machine decides now. Two would each say who has an event",
    )
  }
  let decider = Decider::new(volume)
  log.kept = Some(Kept::new(decider.cloud, "admin", volume))
  let server = @http.Server(address, reuse_addr=true)
  say(
    "\{decider.said.length()} events, \{decider.hosts.length()} hosts, decision \{decider.version}, on http://\{address}/",
  )
  // Told to stop, it sends the end of its log.
  errdefer @async.protect_from_cancel(() => {
    if log.kept is Some(kept) {
      kept.stop()
    }
  })
  @async.with_task_group(background => {
    log.start(background)
    background.spawn_bg(no_wait=true, () => decider.look())
    background.spawn_bg(no_wait=true, () => decider.stir())
    background.spawn_bg(no_wait=true, () => decider.publish())
    run(server, background, (asked, body, conn) => {
      let request = asked.request
      let (path, query) = @web.cut(request.path, "?")
      let answer = (status : Int32, said : Json) => {
        let said = @utf8.encode(said.stringify())
        asked.sent(status, said.length().to_int64())
        conn
        ..send_response(status, "", extra_headers={
          "Content-Type": "application/json",
          "Cache-Control": "no-store",
        })
        ..write(said)
        .end_response()
      }
      if request.meth is Get && path == "/health" {
        asked.quiet = true
        let health = decider.health()
        answer(
          if health["ok"] is True {
            200
          } else {
            503
          },
          Json::object(health),
        )
        return
      }
      // Pages for people, by way of the front. Its key is beside what the person says of themselves, and opens nothing else here.
      if request.headers.get("x-front-key") is Some(given) {
        if !same(given, decider.key_of("front")) {
          answer(401, { "error": "it needs the key" })
          return
        }
        let page = match
          read_body(body, request.headers.get("content-length"), most=16_384) {
          Some(bytes) => decider.for_front(request, bytes, background)
          None => @web.Response::text("That's too long.\n", status=413)
        }
        let bytes = @utf8.encode(page.body)
        asked.sent(page.status, bytes.length().to_int64())
        let headers : Map[@http.CaseInsensitiveString, String] = Map([])
        for header in page.headers {
          headers[header.0] = header.1
        }
        conn.send_response(page.status, "", extra_headers=headers)
        if !(request.meth is Head) {
          conn.write(bytes)
        }
        conn.end_response()
        return
      }
      guard decider.asker(request.headers.get("authorization").unwrap_or(""))
        is Some(asker) else {
        answer(401, { "error": "it needs the key" })
        return
      }
      let given : Map[String, String] = Map([])
      for pair in query.unwrap_or("").split("&") {
        let (name, value) = @web.cut(pair.to_owned(), "=")
        given[name] = value.unwrap_or("")
      }
      let number = (name : String) => {
        given.get(name).bind(@web.cast_int).unwrap_or(0).to_int()
      }
      let parts = path.split("/").map(part => part.to_owned()).collect()
      let not_for_it = () => answer(403, { "error": "this key isn't for that" })
      match (request.meth, parts) {
        (Get, ["", "where"]) => {
          asked.quiet = true
          if asker is Host(_) {
            not_for_it()
            return
          }
          answer(200, decider.where_they_are(number("after")))
        }
        _ if asker is Front => not_for_it()
        (Get, ["", "hosts"]) => {
          asked.quiet = true
          asked.waits = true
          asked.quiet = true
          let host = given.get("host").unwrap_or("")
          if asker is Host(own) && own != host {
            not_for_it()
            return
          }
          if !decider.hosts.contains(host) {
            answer(404, { "error": "there's no such host in the index" })
            return
          }
          let told = decider.hosts(
            host,
            number("after"),
            @cmp.minimum(number("wait"), WAITING),
            given.get("people").bind(@web.cast_int).map(n => n.to_int()),
            given.get("index"),
          )
          answer(200, ToJson::to_json(told))
        }
        (Post, ["", "reports"]) => {
          guard read_body(
              body,
              request.headers.get("content-length"),
              most=16_384,
            )
            is Some(bytes) else {
            answer(413, { "error": "it's too long" })
            return
          }
          let report : @moving.Report = @json.from_json(
            @json.parse(@utf8.decode_lossy(bytes)),
          ) catch {
            e => {
              answer(422, { "error": Json::string("not a report: \{e}") })
              return
            }
          }
          if asker is Host(own) && own != report.host {
            not_for_it()
            return
          }
          guard decider.said.get(report.name) is Some(said) else {
            answer(404, { "error": "there's no such event" })
            return
          }
          ignore(
            decider.decide(
              said,
              if report.ready {
                "\{report.host} has loaded \{report.copy}"
              } else {
                "\{report.host} closed it, with \{report.copy}"
              },
              version => said.take(report, version),
            ),
          )
          // Only of this one, as other news may have come before it.
          answer(
            200,
            ToJson::to_json(
              (
                {
                  people: None,
                  index: None,
                  version: decider.version,
                  addresses: decider.hosts,
                  events: decider.said.get(report.name).iter().collect(),
                } : Told),
            ),
          )
        }
        _ if asker is Host(_) => not_for_it()
        // Gives someone a new password. (What's sent is never in the log.)
        (Post, ["", "passwords"]) => {
          guard read_body(
              body,
              request.headers.get("content-length"),
              most=16_384,
            )
            is Some(bytes) else {
            answer(413, { "error": "it's too long" })
            return
          }
          let given = @json.parse(@utf8.decode_lossy(bytes)) catch {
            _ => Json::null()
          }
          guard given
            is { "userid": String(name), "password": String(word), .. } &&
            word != "" &&
            !word.contains("\n") else {
            answer(422, { "error": "it needs a userid and a password" })
            return
          }
          if !decider.knows(name) {
            answer(404, { "error": "there's no such user" })
            return
          }
          decider.set_password(name, "\{name}:\{@web.apr1(word, salt())}")
          answer(200, { "n": Json::number(decider.people.to_double()) })
        }
        (Get, ["", "events"]) => answer(200, decider.list(None))
        (Get, ["", "events", name]) =>
          answer(
            if decider.said.contains(name) {
              200
            } else {
              404
            },
            decider.list(Some(name)),
          )
        (Post, ["", "events", name, what]) =>
          try decider.ask(name, what, given) catch {
            @moving.Refused(why) => answer(409, { "error": Json::string(why) })
            e => raise e
          } noraise {
            _ => answer(200, decider.list(Some(name)))
          }
        _ => answer(404, { "error": "there's nothing here" })
      }
    })
  })
}
