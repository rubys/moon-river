// Copies of events, in the cloud. An event of this host's that has changed is copied there a few minutes later, so that
// a machine that's lost takes no more than that with it. Each copy is a new file, and none ever takes the place of
// another: going back to before a mistake is choosing an older one. docs/PLAN.md, "Where an event is, and moving it".
//
// An event is only sent if it's this host's (HOST). Which are is said by the admin's machine, and may change (moves.mbt), or, if there's
// none to ask (ADMIN_URL), by the index. In a trial none is, so nothing's ever sent.

///|
/// What has to be known after a restart, in a file for each event.
#derive(ToJson, FromJson)
priv struct Note {
  /// Whose turn's it is, such as 57-iad, and the copy that it began from.
  turn : String
  from : String
  /// The last copy of that turn that's known to be in the cloud, or 0.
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
  volume : String
  /// Milliseconds from a change until it's sent.
  soon : Int64
  /// How long after a change it's a problem that it isn't there.
  late : Int64
  /// The first wait after a failure.
  retry : Int64
  /// Who has which event, as far as this host knows, by the name of its database.
  mut said : Map[String, @moving.Said]
  /// The last decision that it has been told of, with all before it.
  mut version : Int32
  /// Where that's asked, if it can change.
  admin : Admin?
  /// The index here, and the number of the last changed password that's in it. Nothing is known of those at a start.
  index : @db.Db
  /// Which index it was last told of, and has.
  mut index_told : String
  mut people : Int32
  /// Where the other hosts are.
  mut addresses : Map[String, String]
  /// What's on this machine's disk, also of events that were this host's. It's here once all of it is.
  dues : Map[String, Due]
  /// Held while an event's file is copied, sent or replaced.
  locks : Map[String, @async.Mutex]
  /// There may be something to send, or something to do about a move.
  ready : @cond_var.Cond
  stir : @cond_var.Cond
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
  let admin = Admin::new()
  let said : Map[String, @moving.Said] = Map([])
  if admin is None {
    guard @app.events_on(index, host) is Some(names) else {
      fail("HOST is \{host}, but the index has no such host for moon-river")
    }
    for name in names {
      said[name] = @moving.start(name, host, "db/\{name}.sqlite3")
    }
  }
  let home : Home = {
    cloud,
    host,
    volume,
    soon: milliseconds("SEND_AFTER", 300_000),
    late: milliseconds("LATE_AFTER", 900_000),
    retry: milliseconds("RETRY_AFTER", 10_000),
    said,
    version: 0,
    admin,
    index,
    people: 0,
    index_told: if admin is Some(_) {
      digest_of(index)
    } else {
      ""
    },
    addresses: Map([]),
    dues: Map([]),
    locks: Map([]),
    ready: Cond(),
    stir: Cond(),
  }
  log.kept = Some(Kept::new(cloud, host, volume))
  @fs.mkdir("\{volume}/home", recursive=true, allow_exist=true)
  if admin is Some(_) {
    home.remember()
  }
  for file in @fs.readdir("\{volume}/home") {
    guard file.strip_suffix(".json") is Some(name) &&
      file != SAID &&
      @fs.exists("\{volume}/\{name}.sqlite3") else {
      continue
    }
    let name = name.to_owned()
    let due = home.add(
      name,
      @json.from_json(@json.parse(@fs.read_file(home.note_of(name)).text())),
    )
    // What a machine that was lost, or stopped at once, hadn't sent.
    if due.note.since > 0 {
      // It has waited already.
      due.changed = @async.now() - home.soon
      say("\{name} may have changes that weren't sent")
    }
  }
  say(
    "\{home.ours()} events are this host's, \{host}, and copied to the cloud when they change",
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
/// How many events are this host's.
fn Home::ours(self : Home) -> Int32 {
  self.said.values().filter(said => said.owner == self.host).count()
}

///|
fn Due::unsent(self : Due) -> Bool {
  self.changed > 0 || self.note.since > 0
}

///|
fn Due::disk(self : Due) -> @moving.Disk {
  { turn: self.note.turn, from: self.note.from, unsent: self.unsent(), }
}

///|
/// The last copy that this is, or comes after.
fn Due::copy(self : Due) -> String {
  if self.note.n > 0 {
    @cloud.copy(self.name, self.note.turn, self.note.n)
  } else {
    self.note.from
  }
}

///|
/// What this host is to do about an event, or None if it doesn't know who has it.
fn Home::act(self : Home, name : String) -> @moving.Act? {
  self.said
  .get(name)
  .map(said => said.act(self.host, self.dues.get(name).map(due => due.disk())))
}

///|
fn Home::lock(self : Home, name : String) -> @async.Mutex {
  match self.locks.get(name) {
    Some(lock) => lock
    None => {
      let lock = @async.Mutex()
      self.locks[name] = lock
      lock
    }
  }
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
/// The number of the last copy after the `n`th that a turn has in the cloud, or `n` if there's none.
async fn newest(
  cloud : @cloud.Cloud,
  name : String,
  turn : String,
  n : Int32,
) -> Int32 {
  let folder = @cloud.folder(name, turn)
  for n = n {
    let now = (@env.now() / 1000UL).reinterpret_as_int64()
    let (response, data) = @async.with_timeout(20000, () => {
      let (response, data) = @http.get(
        cloud.address(
          "GET",
          "",
          now~,
          lasting=300,
          query=@cloud.listing(name, turn, n),
        ),
        headers=strictly({}),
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
/// This host's own event, copied here if it isn't: the last copy of its turn or, before there's one, the copy that the
/// turn began from. Nobody has it open.
async fn Home::fetch(self : Home, name : String) -> Due {
  let lock = self.lock(name)
  lock.acquire()
  defer lock.release()
  if self.act(name) is Some(Again) && self.said.get(name) is Some(said) {
    self.clear(name)
    let turn = said.folder()
    let n = newest(self.cloud, name, turn, 0)
    let key = if n > 0 { @cloud.copy(name, turn, n) } else { said.from }
    self.load(name, key, turn~, from=said.from, n~)
  }
  guard self.dues.get(name) is Some(due) else {
    fail("\{name} isn't here, and isn't to be")
  }
  due
}

///|
/// Sends what's here of an event before something else takes its place. The caller has its lock.
async fn Home::clear(self : Home, name : String) -> Unit {
  guard self.dues.get(name) is Some(due) else { return }
  if due.writing > 0 {
    fail("it's being changed")
  }
  if due.changed == 0 && due.note.since > 0 {
    // Something was asked of it that changed nothing.
    self.sent(due, due.count)
  }
  if due.changed > 0 {
    self.send(due)
  }
  if due.unsent() {
    fail("it was changed while it was sent")
  }
}

///|
/// Puts a copy that's in the cloud on this disk, in the place of what's there. The caller has its lock.
async fn Home::load(
  self : Home,
  name : String,
  key : String,
  turn~ : String,
  from~ : String,
  n~ : Int32,
) -> Unit {
  let started = @env.now()
  let file = "\{self.volume}/\{name}.sqlite3"
  let (response, bytes) = @async.with_timeout(30000, () => {
    let (response, data) = @http.get(
      self.address("GET", key),
      headers=strictly({}),
    )
    (response, data.binary())
  })
  match response.code {
    200 => ()
    404 if key.has_prefix("db/") => raise Missing(name)
    code => fail("\{key}: the cloud answered \{code}")
  }
  if !bytes.has_prefix(b"SQLite format 3\x00") {
    fail("\{key} isn't a database")
  }
  // If this ends anywhere in here, there's a note without a database, which is as if there were neither.
  self.dues.remove(name)
  for part in ["", "-journal"] {
    if @fs.exists(file + part) {
      @fs.remove(file + part)
    }
  }
  let due = self.add(name, {
    turn,
    from,
    n,
    stamp: response.headers.get(@cloud.CHANGED).unwrap_or(""),
    writer: "\{self.host}-\{new_key()}",
    since: 0,
    doubt: false,
  })
  // It's not here until it is.
  self.dues.remove(name)
  self.save(due)
  @fs.write_file("\{file}.part", bytes, permission=0o600)
  @fs.rename("\{file}.part", file, replace=true)
  self.dues[name] = due
  say("fetched \{key}: \{bytes.length()} bytes, \{@env.now() - started} ms")
}

///|
/// This event can't be changed here, or not now: it's being moved, or has been.
suberror Shut {
  Shut
}

///|
/// Before something that may change an event: if this stops in the middle of it, the change is still sent later.
async fn Home::before(self : Home, due : Due) -> Unit {
  // Nothing waits between these, so an event that's being closed either sees this, or isn't changed.
  guard self.act(due.name) is Some(Open) &&
    self.dues.get(due.name) is Some(now) &&
    physical_equal(now, due) else {
    raise Shut
  }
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
/// Whether or not anything was changed, it's not being changed any more.
fn Home::over(self : Home, due : Due) -> Unit {
  due.writing -= 1
  if !(self.act(due.name) is Some(Open)) {
    self.stir.signal()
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
    let lock = self.lock(due.name)
    lock.acquire()
    defer lock.release()
    // (It may have been sent meanwhile.)
    if due.changed > 0 {
      self.send(due)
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
      note(
        "ERROR",
        "\{due.name} isn't in the cloud yet, try \{due.failures}: \{e}",
      )
    }
  }
}

///|
/// Puts a copy of an event in the cloud, in the folder of the turn that it's of, whoever has the event now. The caller has its lock.
async fn Home::send(self : Home, due : Due) -> Unit {
  let started = @env.now()
  let copy = "\{self.volume}/home/\{due.name}.copy"
  if @fs.exists(copy) {
    @fs.remove(copy)
  }
  // From here to the end of the copy nothing waits, so it's of one moment, and whatever's changed after is still unsent.
  let count = due.count
  let order = log.next()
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
    let key = @cloud.copy(due.name, due.note.turn, n)
    let code = self.put(due, key, bytes, stamp) catch {
      e if @async.is_being_cancelled() => raise e
      // If the name's taken, the cloud may hang up while it's still being sent, and then its answer is lost.
      e =>
        if newest(self.cloud, due.name, due.note.turn, n - 1) >= n {
          412
        } else {
          raise e
        }
    }
    match code {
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
        n = newest(self.cloud, due.name, due.note.turn, n) + 1
      }
      code => fail("the cloud answered \{code}")
    }
  }
  due.note.n = n
  due.note.stamp = stamp
  self.sent(due, count)
  say(
    "sent \{@cloud.copy(due.name, due.note.turn, n)}: \{bytes.length()} bytes, \{@env.now() - started} ms",
    more={
      "copy": Json::string(@cloud.copy(due.name, due.note.turn, n)),
      "tenant": Json::string(due.name),
      "order": Json::string(order),
    },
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
    let (response, client) = @http.get_stream(
      self.address("GET", key),
      headers=strictly({ "Range": "bytes=0-0" }),
    )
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
    "events": number(self.ours().to_int64()),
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
