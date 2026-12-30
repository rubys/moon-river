// Sending events home. What's changed in an event that's this host's to run is copied to the cloud about a minute later,
// so that a machine that's lost takes no more than that with it. Once nothing has changed for a while, or when this
// stops, whatever copies the cloud to the admin's machine is told (WEBHOOK).
//
// An event is only sent if the index says it's on this host (HOST). In a trial none is, so nothing's ever sent.
// A copy is only ever put in the place of the one it came from. If someone else has changed that, this one is kept
// apart, and the log says so: neither is lost.

///|
/// What has to be known after a restart, in a file for each event.
#derive(ToJson, FromJson)
priv struct Note {
  /// Which version in the cloud this copy came from, or was last sent as. "" if there was none.
  mut from : String
  /// When that says it was changed.
  mut stamp : String
  /// What this copy signs with, to know its own again if it's not told that a sending worked.
  writer : String
  /// There may be something here that isn't there.
  mut unsent : Bool
  /// What's left to do for what was sent: 2 to have it copied on, 1 to tell that there's something to copy.
  mut rest : Int32
  /// Someone else changed the event.
  mut apart : Bool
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
  mut last : Int64
  mut failures : Int32
  /// Not before this, after a failure.
  mut next : Int64
}

///|
priv struct Home {
  cloud : @cloud.Cloud
  host : String
  hook : String?
  volume : String
  /// Milliseconds from a change until it's sent.
  soon : Int64
  /// How long nothing has to change before the admin's machine is told.
  quiet : Int64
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
    hook: env("WEBHOOK"),
    volume,
    soon: milliseconds("SEND_AFTER", 60_000),
    quiet: milliseconds("TELL_AFTER", 900_000),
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
      if due.note.unsent {
        due.changed = @async.now()
        say("\{name} may have changes that weren't sent")
      }
      due.last = @async.now()
    }
  }
  say(
    "\{names.length()} events are this host's, \{host}, and sent home\{if home.hook is None { "; there's no WEBHOOK to tell" } else { "" }}",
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
) -> String {
  let now = (@env.now() / 1000UL).reinterpret_as_int64()
  self.cloud.address(meth, key, now~, lasting=300, headers~)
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
    last: 0,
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
      "\{name} is this host's, but the copy here doesn't say which version it came from: it was copied before this host had it",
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
/// Copies an event of this host's here, unless it's here, and notes which version it is.
async fn Home::fetch(self : Home, name : String) -> Due {
  let file = "\{self.volume}/\{name}.sqlite3"
  if @fs.exists(file) {
    return self.known(name)
  }
  let started = @env.now()
  let (response, bytes) = @async.with_timeout(30000, () => {
    let (response, data) = @http.get(self.address("GET", "db/\{name}.sqlite3"))
    (response, data.binary())
  })
  match response.code {
    200 => ()
    404 => raise Missing(name)
    code => fail("\{name}: the cloud answered \{code}")
  }
  guard response.headers.get("etag") is Some(from) else {
    fail("\{name}: the cloud doesn't say which version it is")
  }
  if !bytes.has_prefix(b"SQLite format 3\x00") {
    fail("\{name} isn't a database")
  }
  let due = self.add(name, {
    from,
    stamp: response.headers.get(@cloud.CHANGED).unwrap_or(""),
    writer: "\{self.host}-\{new_key()}",
    unsent: false,
    rest: 0,
    apart: false,
  })
  // Before the copy, so that there's never one without the other.
  self.save(due)
  @fs.write_file("\{file}.part", bytes, permission=0o600)
  @fs.rename("\{file}.part", file, replace=true)
  say("fetched \{name}: \{bytes.length()} bytes, \{@env.now() - started} ms")
  due
}

///|
/// Before something that may change an event: if this stops in the middle of it, the change is still sent later.
async fn Home::before(self : Home, due : Due) -> Unit {
  due.writing += 1
  due.noting.acquire()
  defer due.noting.release()
  if !due.note.unsent {
    due.note.unsent = true
    self.save(due) catch {
      e => {
        due.note.unsent = false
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
    }
    due.last = now
    due.count += 1
    self.ready.signal()
  }
}

///|
/// When there's next something to do for an event, if there is.
fn Due::at(self : Due, home : Home) -> Int64? {
  let at = if self.changed > 0 {
    self.changed + home.soon
  } else if self.note.rest == 2 {
    0
  } else if self.note.rest == 1 {
    self.last + home.quiet
  } else {
    return None
  }
  Some(@cmp.maximum(at, self.next))
}

///|
async fn Home::run(self : Home) -> Unit {
  for ;; {
    // What's changed by something that wasn't expected to isn't noted yet.
    for due in self.dues.values().collect() {
      if due.changed > 0 && !due.note.unsent {
        due.note.unsent = true
        self.note_down(due) catch {
          e if @async.is_being_cancelled() => raise e
          e => {
            due.note.unsent = false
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
    if due.changed > 0 {
      self.send(due)
    } else if due.note.rest == 2 {
      self.enter(due)
    } else if due.note.rest == 1 {
      self.tell()
    }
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
      note("ERROR", "\{due.name} isn't home yet, try \{due.failures}: \{e}")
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
  let date = {
    let db = open_database(due.file)
    defer db.sql.close()
    if db.count("SELECT count(*) FROM events", []) == 0 {
      fail("there's no event in it")
    }
    let date = db.value("SELECT date FROM events", []).text()
    db.exec("VACUUM INTO ?", [Text(copy)])
    date
  }
  let bytes = @fs.read_file(copy).binary()
  @fs.remove(copy)
  let key = "db/\{due.name}.sqlite3"
  let now = (@env.now() / 1000UL).reinterpret_as_int64()
  let mut changed = @cloud.after(now, due.note.stamp)
  let mut code = if due.note.apart {
    412
  } else {
    self.put(due, key, bytes, changed, whole=false)
  }
  // It may be this copy's own, from a try whose answer never came.
  if code == 412 && !due.note.apart && self.is_own(due, key) {
    changed = @cloud.after(now, due.note.stamp)
    code = self.put(due, key, bytes, changed, whole=false)
  }
  match code {
    200 => ()
    412 => {
      if !due.note.apart {
        due.note.apart = true
        self.note_down(due)
      }
      let key = "apart/\{due.name}.\{due.note.writer}.sqlite3"
      let code = self.put(due, key, bytes, changed, whole=true)
      if code != 200 {
        fail("the cloud answered \{code}")
      }
      note(
        "ERROR",
        "\{due.name} was changed by someone else since it came here. What's here is kept apart, as \{key}, and hasn't replaced theirs",
      )
      self.sent(due, count)
      return
    }
    code => fail("the cloud answered \{code}")
  }
  due.note.stamp = changed
  due.note.rest = 2
  self.sent(due, count)
  say("sent \{due.name}: \{bytes.length()} bytes, \{@env.now() - started} ms")
  self.enter(due, date~)
}

///|
/// All of it is in the cloud as it was after `count` changes, unless something is about to change.
async fn Home::sent(self : Home, due : Due, count : Int32) -> Unit {
  due.noting.acquire()
  defer due.noting.release()
  due.changed = if due.count == count { 0 } else { @async.now() }
  if due.changed == 0 && due.writing == 0 {
    due.note.unsent = false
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
/// The answer to putting a file there: 412 if `whole` is false and it isn't the version this copy came from.
async fn Home::put(
  self : Home,
  due : Due,
  key : String,
  bytes : Bytes,
  changed : String,
  whole~ : Bool,
) -> Int32 {
  let signed = Map([(@cloud.CHANGED, changed), (@cloud.WRITER, due.note.writer)])
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  for name, value in signed {
    headers[name] = value
  }
  if !whole {
    if due.note.from == "" {
      headers["If-None-Match"] = "*"
    } else {
      headers["If-Match"] = due.note.from
    }
  }
  let (response, _) = @async.with_timeout(60000, () => {
    @http.put(self.address("PUT", key, headers=signed), bytes, headers~)
  })
  if response.code == 200 && !whole {
    guard response.headers.get("etag") is Some(from) else {
      fail("the cloud doesn't say which version it now has")
    }
    due.note.from = from
  }
  response.code
}

///|
/// Whether what's in the cloud was sent from this copy. If so, this copy is what comes after it, and has to say so.
async fn Home::is_own(self : Home, due : Due, key : String) -> Bool {
  let response = @async.with_timeout(20000, () => {
    let (response, client) = @http.get_stream(self.address("GET", key), headers={
      "Range": "bytes=0-0",
    })
    client.close()
    response
  })
  guard response.code is (200 | 206) &&
    response.headers.get(@cloud.WRITER) is Some(writer) &&
    writer == due.note.writer &&
    response.headers.get("etag") is Some(from) else {
    return false
  }
  due.note.from = from
  due.note.stamp = response.headers.get(@cloud.CHANGED).unwrap_or("")
  true
}

///|
/// Has what was sent copied on, when that's next done.
async fn Home::enter(self : Home, due : Due, date~ : String? = None) -> Unit {
  let date = match date {
    Some(_) => date
    None => {
      let db = open_database(due.file)
      defer db.sql.close()
      db.value("SELECT date FROM events", []).text()
    }
  }
  let (key, entry) = @cloud.inventory(
    due.name,
    due.note.from,
    date,
    due.note.stamp,
  )
  let (response, _) = @async.with_timeout(20000, () => {
    @http.put(self.address("PUT", key), @utf8.encode(entry), headers={
      "Content-Type": "application/json",
    })
  })
  if response.code != 200 {
    fail("the cloud answered \{response.code} for \{key}")
  }
  due.note.rest = if self.hook is None { 0 } else { 1 }
  self.note_down(due)
}

///|
/// Tells that there's something in the cloud to copy, which does for every event that's there.
async fn Home::tell(self : Home) -> Unit {
  guard self.hook is Some(hook) else { return }
  let told = self.dues.values().filter(due => due.note.rest == 1).collect()
  let stamps = told.map(due => due.note.stamp)
  // It answers once it's all been copied.
  let (response, _) = @async.with_timeout(120_000, () => @http.get(hook))
  if response.code != 200 {
    fail("the webhook answered \{response.code}")
  }
  for i, due in told {
    // (One may have been sent since.)
    if due.note.rest == 1 && due.note.stamp == stamps[i] {
      due.note.rest = 0
      self.note_down(due)
    }
  }
  say("told of \{told.length()} events")
}

///|
/// Sends what's left when this is told to stop. Nothing else is running by now.
async fn Home::stop(self : Home) -> Unit {
  for due in self.dues.values().collect() {
    // Something was asked of it that changed nothing.
    if due.note.unsent && due.changed == 0 {
      self.sent(due, due.count)
    }
  }
  let left = self.dues.values().filter(due => due.at(self) is Some(_)).collect()
  if left.is_empty() {
    return
  }
  @async.with_timeout(STOPPING, () => {
    for tries in 0..<2 {
      for due in left {
        if due.changed > 0 || due.note.rest == 2 {
          self.step(due)
        }
      }
      if left.any(due => due.note.rest == 1) {
        self.tell() catch {
          e => note("ERROR", "not told, try \{tries + 1}: \{e}")
        }
      }
      if left.iter().all(due => due.changed == 0 && due.note.rest == 0) {
        break
      }
    }
  }) catch {
    _ => ()
  }
  let names = left
    .filter(due => due.changed > 0 || due.note.rest > 0)
    .map(due => due.name)
  if names.is_empty() {
    say("everything is home")
  } else {
    note("ERROR", "stopping, and not home yet: \{names.join(", ")}")
  }
}
