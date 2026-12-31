// Copies of events, in the cloud. An event of this host's that has changed is copied there a few minutes later, so that
// a machine that's lost takes no more than that with it. Each copy is a new file, and none ever takes the place of
// another: going back to before a mistake is choosing an older one. docs/PLAN.md, "Where an event is, and moving it".
//
// An event is only sent if the index says it's on this host (HOST). In a trial none is, so nothing's ever sent.

///|
/// What has to be known after a restart, in a file for each event.
#derive(ToJson, FromJson)
priv struct Note {
  /// The last copy of this host's turn that's known to be in the cloud, or 0.
  mut n : Int32
  /// When that says the event was changed.
  mut stamp : String
  /// What this copy signs with, to know its own if it's not told that a sending worked.
  writer : String
  /// Since when there may be something here that isn't there, in milliseconds since 1970, or 0.
  mut since : Int64
  /// There was a copy that this didn't know of and didn't send. Something else is this host too, or this began from a copy that wasn't the last.
  mut doubt : Bool
}

///|
/// An event that's sent home.
priv struct Due {
  name : String
  file : String
  note : Note
  /// Held while the note is written.
  noting : @async.Mutex
  /// Requests that may be changing it now.
  mut writing : Int32
  /// How many times it has changed since this started.
  mut count : Int32
  /// The first change that hasn't been sent, in milliseconds, or 0, and the last one of all. Only a copy that's known to
  /// have been stored makes it 0: sending can end anywhere, as when this is told to stop, without a word.
  mut changed : Int64
  mut failures : Int32
  /// Not before this, after a failure.
  mut next : Int64
}

///|
priv struct Home {
  cloud : @cloud.Cloud
  host : String
  /// This host's turn to have its events. Until they can be moved, it's the first.
  turn : String
  volume : String
  /// Milliseconds from a change until it's sent.
  soon : Int64
  /// How long after a change it's a problem that it isn't there.
  late : Int64
  /// The first wait after a failure.
  retry : Int64
  /// The databases that are this host's.
  ours : Map[String, Unit]
  dues : Map[String, Due]
  ready : @cond_var.Cond
}

///|
const PATIENCE = 300_000L

///|
/// How long there is to send everything when it's told to stop.
const STOPPING = 25_000

///|
fn milliseconds(name : String, otherwise : Int64) -> Int64 {
  env(name).bind(@web.cast_int).unwrap_or(otherwise)
}

///|
/// None if this program has no HOST: then nothing is sent.
async fn Home::new(index : @db.Db, from : String, volume : String) -> Home? {
  guard env("HOST") is Some(host) else { return None }
  guard from == "cloud" && cloud() is Some(cloud) else {
    fail(
      "HOST is \{host}, so events are sent home, but EVENTS_FROM isn't cloud",
    )
  }
  guard @app.events_on(index, host) is Some(names) else {
    fail("HOST is \{host}, but the index has no such host for moon-river")
  }
  let home : Home = {
    cloud,
    host,
    turn: "1-\{host}",
    volume,
    soon: milliseconds("SEND_AFTER", 300_000),
    late: milliseconds("LATE_AFTER", 900_000),
    retry: milliseconds("RETRY_AFTER", 10_000),
    ours: Map([]),
    dues: Map([]),
    ready: Cond(),
  }
  for name in names {
    home.ours[name] = ()
  }
  @fs.mkdir("\{volume}/home", recursive=true, allow_exist=true)
  // What a machine that was lost, or stopped at once, hadn't sent.
  for name in names {
    if @fs.exists(home.note_of(name)) && @fs.exists("\{volume}/\{name}.sqlite3") {
      let due = home.known(name)
      if due.note.since > 0 {
        // It has waited already.
        due.changed = @async.now() - home.soon
        say("\{name} may have changes that weren't sent")
      }
    }
  }
  say(
    "\{names.length()} events are this host's, \{host}, and copied to the cloud when they change",
  )
  Some(home)
}

///|
fn Home::note_of(self : Home, name : String) -> String {
  "\{self.volume}/home/\{name}.json"
}

///|
/// Signs an address for a request that has these headers.
fn Home::address(
  self : Home,
  meth : String,
  key : String,
  headers~ : Map[String, String] = Map([]),
  query~ : Array[(String, String)] = [],
) -> String {
  let now = (@env.now() / 1000UL).reinterpret_as_int64()
  self.cloud.address(meth, key, now~, lasting=300, headers~, query~)
}

///|
fn Home::add(self : Home, name : String, note : Note) -> Due {
  let due : Due = {
    name,
    file: "\{self.volume}/\{name}.sqlite3",
    note,
    noting: Mutex(),
    writing: 0,
    count: 0,
    changed: 0,
    failures: 0,
    next: 0,
  }
  self.dues[name] = due
  due
}

///|
/// One whose copy is here already.
async fn Home::known(self : Home, name : String) -> Due {
  if self.dues.get(name) is Some(due) {
    return due
  }
  guard @fs.exists(self.note_of(name)) else {
    fail(
      "\{name} is this host's, but the copy here doesn't say which it is: it was copied before this host had it",
    )
  }
  let note : Note = @json.from_json(
    @json.parse(@fs.read_file(self.note_of(name)).text()),
  )
  self.add(name, note)
}

///|
async fn Home::save(self : Home, due : Due) -> Unit {
  let file = self.note_of(due.name)
  @fs.write_file(
    "\{file}.part",
    @utf8.encode(ToJson::to_json(due.note).stringify()),
    permission=0o600,
  )
  @fs.rename("\{file}.part", file, replace=true)
}

///|
/// The number of the last copy after the `n`th that this host's turn has in the cloud, or `n` if there's none.
async fn Home::newest(self : Home, name : String, n : Int32) -> Int32 {
  let folder = @cloud.folder(name, self.turn)
  for n = n {
    let (response, data) = @async.with_timeout(20000, () => {
      let (response, data) = @http.get(
        self.address("GET", "", query=@cloud.listing(name, self.turn, n)),
      )
      (response, data.binary())
    })
    if response.code != 200 {
      fail("the cloud answered \{response.code} for what's in \{folder}")
    }
    let (last, more) = @cloud.newest(@utf8.decode_lossy(data), folder)
    guard more else { break @cmp.maximum(n, last) }
    guard last > n else { fail("\{folder} has more, and not what") }
    continue last
  }
}

///|
/// Copies an event of this host's here, unless it's here: the last copy that this host sent or, before there's one,
/// the event as it was when this host was given it.
async fn Home::fetch(self : Home, name : String) -> Due {
  let file = "\{self.volume}/\{name}.sqlite3"
  if @fs.exists(file) {
    return self.known(name)
  }
  let started = @env.now()
  let n = self.newest(name, 0)
  let key = if n > 0 {
    @cloud.copy(name, self.turn, n)
  } else {
    "db/\{name}.sqlite3"
  }
  let (response, bytes) = @async.with_timeout(30000, () => {
    let (response, data) = @http.get(self.address("GET", key))
    (response, data.binary())
  })
  match response.code {
    200 => ()
    404 if n == 0 => raise Missing(name)
    code => fail("\{key}: the cloud answered \{code}")
  }
  if !bytes.has_prefix(b"SQLite format 3\x00") {
    fail("\{key} isn't a database")
  }
  let due = self.add(name, {
    n,
    stamp: response.headers.get(@cloud.CHANGED).unwrap_or(""),
    writer: "\{self.host}-\{new_key()}",
    since: 0,
    doubt: false,
  })
  // Before the copy, so that there's never one without the other.
  self.save(due)
  @fs.write_file("\{file}.part", bytes, permission=0o600)
  @fs.rename("\{file}.part", file, replace=true)
  say("fetched \{key}: \{bytes.length()} bytes, \{@env.now() - started} ms")
  due
}

///|
/// Before something that may change an event: if this stops in the middle of it, the change is still sent later.
async fn Home::before(self : Home, due : Due) -> Unit {
  due.writing += 1
  due.noting.acquire()
  defer due.noting.release()
  if due.note.since == 0 {
    due.note.since = clock()
    self.save(due) catch {
      e => {
        due.note.since = 0
        due.writing -= 1
        raise e
      }
    }
  }
}

///|
/// After it. `changed`: whether anything was.
fn Home::after(self : Home, due : Due, changed : Bool) -> Unit {
  if changed {
    let now = @async.now()
    if due.changed == 0 {
      due.changed = now
      // (It may have been noted for something that changed nothing, long ago.)
      if due.note.since > 0 {
        due.note.since = clock()
      }
    }
    due.count += 1
    self.ready.signal()
  }
}

///|
/// Milliseconds since 1970.
fn clock() -> Int64 {
  @env.now().reinterpret_as_int64()
}

///|
/// When there's next something to do for an event, if there is.
fn Due::at(self : Due, home : Home) -> Int64? {
  guard self.changed > 0 else { return None }
  Some(@cmp.maximum(self.changed + home.soon, self.next))
}

///|
async fn Home::run(self : Home) -> Unit {
  for ;; {
    // What's changed by something that wasn't expected to isn't noted yet.
    for due in self.dues.values().collect() {
      if due.changed > 0 && due.note.since == 0 {
        due.note.since = clock()
        self.note_down(due) catch {
          e if @async.is_being_cancelled() => raise e
          e => {
            due.note.since = 0
            note("ERROR", "\{due.name} can't be noted as changed: \{e}")
          }
        }
      }
    }
    let mut soonest : (Int64, Due)? = None
    for _, due in self.dues {
      if due.at(self) is Some(at) &&
        (match soonest {
          Some((other, _)) => at < other
          None => true
        }) {
        soonest = Some((at, due))
      }
    }
    let now = @async.now()
    match soonest {
      Some((at, due)) if at <= now => self.step(due)
      _ => {
        let wait = match soonest {
          Some((at, _)) => @cmp.minimum(at - now, PATIENCE)
          None => PATIENCE
        }
        @async.with_timeout(wait.to_int(), () => self.ready.wait()) catch {
          e if @async.is_being_cancelled() => raise e
          _ => ()
        }
      }
    }
  }
}

///|
/// Does what's next for an event. If that fails it's tried again, later each time.
async fn Home::step(self : Home, due : Due) -> Unit {
  try {
    self.send(due)
    due.failures = 0
    due.next = 0
  } catch {
    e if @async.is_being_cancelled() => raise e
    e => {
      due.failures += 1
      let wait = @cmp.minimum(
        self.retry << @cmp.minimum(due.failures - 1, 5),
        PATIENCE,
      )
      due.next = @async.now() + wait
      note(
        "ERROR",
        "\{due.name} isn't in the cloud yet, try \{due.failures}: \{e}",
      )
    }
  }
}

///|
/// Puts a copy of an event in the cloud.
async fn Home::send(self : Home, due : Due) -> Unit {
  let started = @env.now()
  let copy = "\{self.volume}/home/\{due.name}.copy"
  if @fs.exists(copy) {
    @fs.remove(copy)
  }
  // From here to the end of the copy nothing waits, so it's of one moment, and whatever's changed after is still unsent.
  let count = due.count
  {
    let db = open_database(due.file)
    defer db.sql.close()
    if db.count("SELECT count(*) FROM events", []) == 0 {
      fail("there's no event in it")
    }
    db.exec("VACUUM INTO ?", [Text(copy)])
  }
  let bytes = @fs.read_file(copy).binary()
  @fs.remove(copy)
  let now = (@env.now() / 1000UL).reinterpret_as_int64()
  let stamp = @cloud.after(now, due.note.stamp)
  let mut n = due.note.n + 1
  for tries in 0..<5 {
    let key = @cloud.copy(due.name, self.turn, n)
    match self.put(due, key, bytes, stamp) {
      200 => break
      // There's one by that name. If it's this copy's own, from a try whose answer never came, one more does no harm.
      412 if tries < 4 => {
        if !self.is_own(due, key) && !due.note.doubt {
          due.note.doubt = true
          self.note_down(due)
          note(
            "ERROR",
            "\{key} was there already, and this didn't send it. Something else is \{self.host} too, or what's here began from an older copy. Both are kept",
          )
        }
        n = self.newest(due.name, n) + 1
      }
      code => fail("the cloud answered \{code}")
    }
  }
  due.note.n = n
  due.note.stamp = stamp
  self.sent(due, count)
  say(
    "sent \{@cloud.copy(due.name, self.turn, n)}: \{bytes.length()} bytes, \{@env.now() - started} ms",
  )
}

///|
/// All of it is in the cloud as it was after `count` changes, unless something is about to change.
async fn Home::sent(self : Home, due : Due, count : Int32) -> Unit {
  due.noting.acquire()
  defer due.noting.release()
  due.changed = if due.count == count { 0 } else { @async.now() }
  due.note.since = if due.changed == 0 && due.writing == 0 {
    0
  } else {
    clock()
  }
  self.save(due)
}

///|
async fn Home::note_down(self : Home, due : Due) -> Unit {
  due.noting.acquire()
  defer due.noting.release()
  self.save(due)
}

///|
/// The answer to putting a file there: 412 if there's one already.
async fn Home::put(
  self : Home,
  due : Due,
  key : String,
  bytes : Bytes,
  stamp : String,
) -> Int32 {
  let signed = Map([(@cloud.CHANGED, stamp), (@cloud.WRITER, due.note.writer)])
  let headers : Map[@http.CaseInsensitiveString, String] = {
    "If-None-Match": "*",
  }
  for name, value in signed {
    headers[name] = value
  }
  @async.with_timeout(60000, () => {
    put(self.address("PUT", key, headers=signed), bytes, headers)
  }).code
}

///|
/// Whether a copy that's there was sent from here.
async fn Home::is_own(self : Home, due : Due, key : String) -> Bool {
  let response = @async.with_timeout(20000, () => {
    let (response, client) = @http.get_stream(self.address("GET", key), headers={
      "Range": "bytes=0-0",
    })
    client.close()
    response
  })
  if !(response.code is (200 | 206)) {
    fail("the cloud answered \{response.code} for \{key}")
  }
  response.headers.get(@cloud.WRITER) is Some(writer) &&
  writer == due.note.writer
}

///|
/// How it's going, for whoever looks after this: without names, as anyone may ask. `ok` is false if something that was
/// changed should have been in the cloud by now, or if there's a doubt. An event that hasn't changed isn't counted, however long that is.
fn Home::health(self : Home) -> Map[String, Json] {
  let now = clock()
  let waiting = self.dues.values().filter(due => due.changed > 0).collect()
  let oldest = waiting
    .iter()
    .fold(init=0L, (most, due) => {
      // (Noted a moment later, if it wasn't expected.)
      let since = if due.note.since > 0 { due.note.since } else { now }
      @cmp.maximum(most, now - since)
    })
  let overdue = waiting
    .filter(due => due.note.since > 0 && now - due.note.since > self.late)
    .length()
  let doubts = self.dues.values().filter(due => due.note.doubt).count()
  let number = (n : Int64) => Json::number(n.to_double())
  {
    "ok": Json::boolean(overdue == 0 && doubts == 0),
    "host": Json::string(self.host),
    "events": number(self.ours.length().to_int64()),
    "unsent": number(waiting.length().to_int64()),
    "oldest": number(oldest / 1000),
    "overdue": number(overdue.to_int64()),
    "doubts": number(doubts.to_int64()),
  }
}

///|
/// Sends what's left when this is told to stop. Nothing else is running by now.
async fn Home::stop(self : Home) -> Unit {
  for due in self.dues.values().collect() {
    // Something was asked of it that changed nothing.
    if due.note.since > 0 && due.changed == 0 {
      self.sent(due, due.count)
    }
  }
  let left = self.dues.values().filter(due => due.changed > 0).collect()
  if left.is_empty() {
    return
  }
  @async.with_timeout(STOPPING, () => {
    for _ in 0..<2 {
      for due in left {
        if due.changed > 0 {
          self.step(due)
        }
      }
    }
  }) catch {
    _ => ()
  }
  let names = left.filter(due => due.changed > 0).map(due => due.name)
  if names.is_empty() {
    say("everything is in the cloud")
  } else {
    note("ERROR", "stopping, and not in the cloud yet: \{names.join(", ")}")
  }
}
