// A host's side of moving events: it asks the admin's machine who has which (decide.mbt), and does what follows from it.
// What that is, moving/ says. Hosts ask, and are never asked, so they can be anywhere. While the admin's machine can't
// be reached, a host goes on with what it was last told, which it keeps on its disk.

///|
/// Where that's asked.
priv struct Admin {
  url : String
  key : String
}

///|
fn Admin::new() -> Admin? raise {
  guard env("ADMIN_URL") is Some(url) else { return None }
  guard env("ADMIN_KEY") is Some(key) else {
    fail("ADMIN_URL is set, but there's no ADMIN_KEY")
  }
  Some({
    url: match url.strip_suffix("/") {
      Some(url) => url.to_owned()
      None => url
    },
    key,
  })
}

///|
/// What the admin's machine says when it's asked, and what's kept of it here.
#derive(ToJson, FromJson)
priv struct Told {
  /// Its last decision about anything.
  version : Int32
  addresses : Map[String, String]
  events : Array[@moving.Said]
  /// Passwords that were changed, if it was asked for them and there are any.
  people : People?
  /// Which index is the one now (`digest_of`), if it was asked and that's another than the host's.
  index : String?
}

///|
/// What's changed of who may sign in: up to which change, and for each name the line that `htpasswd` has for it, or "".
#derive(ToJson, FromJson)
priv struct People {
  n : Int32
  lines : Array[(String, String)]
}

///|
/// The file that's kept in, beside the notes of events.
const SAID = "said.json"

///|
/// How long the admin's machine may wait with an answer, if there's nothing new.
const WAITING = 25_000

///|
/// The event is being moved, or it isn't known yet who has it.
suberror Soon {
  Soon
}

///|
/// Another host has the event, at this address.
suberror At {
  At(String)
}

///|
async fn Home::remember(self : Home) -> Unit {
  let file = "\{self.volume}/home/\{SAID}"
  if @fs.exists(file) {
    let told : Told = @json.from_json(@json.parse(@fs.read_file(file).text()))
    self.version = told.version
    self.addresses = told.addresses
    for said in told.events {
      self.said[said.name] = said
    }
  }
}

///|
/// Takes what's newer than what's known. It's on the disk before anything is done about it: a host that forgot that it had
/// closed an event would open it again. `all`: it's everything since what was known, and not only about one event.
async fn Home::hear(self : Home, told : Told, all~ : Bool) -> Unit {
  let lock = self.lock("")
  lock.acquire()
  defer lock.release()
  let new = told.events.filter(said => {
    match self.said.get(said.name) {
      Some(known) => said.version > known.version
      None => true
    }
  })
  let version = if all { told.version } else { self.version }
  if new.is_empty() && told.addresses == self.addresses {
    self.version = version
    return
  }
  let said = self.said.copy()
  for one in new {
    said[one.name] = one
  }
  let kept : Told = {
    version,
    addresses: told.addresses,
    events: said.values().collect(),
    people: None,
    index: None,
  }
  let file = "\{self.volume}/home/\{SAID}"
  @fs.write_file(
    "\{file}.part",
    @utf8.encode(ToJson::to_json(kept).stringify()),
    permission=0o600,
  )
  @fs.rename("\{file}.part", file, replace=true)
  self.said = said
  self.version = version
  self.addresses = told.addresses
  if new.length() > 20 {
    say(
      "told of \{new.length()} events, of which \{self.ours()} are this host's",
    )
  } else {
    for one in new {
      say(
        "told of \{one.name}: \{one.folder()} has it\{if one.to == "" { "" } else { ", and it's moving to \{one.to}\{if one.forced { ", by force" } else { "" }}" }}",
      )
    }
  }
  self.stir.signal()
}

///|
/// Asks the admin's machine for something: what it says, if that's 200.
async fn Admin::ask(self : Admin, path : String, body? : Json) -> Told {
  let headers : Map[@http.CaseInsensitiveString, String] = {
    "Authorization": "Bearer \{self.key}",
  }
  let (response, said) = @async.with_timeout(WAITING + 15_000, () => {
    let (response, data) = match body {
      None => @http.get("\{self.url}\{path}", headers~)
      Some(body) =>
        @http.post(
          "\{self.url}\{path}",
          @utf8.encode(body.stringify()),
          headers~,
        )
    }
    (response, data.text())
  })
  if response.code != 200 {
    fail("it answered \{response.code}: \{clipped(said, 200)}")
  }
  @json.from_json(@json.parse(said))
}

///|
/// Takes passwords that were changed: who has which counts from here on, without a start.
async fn Home::meet(self : Home, people : People) -> Unit {
  self.index.transaction(() => {
    for one in people.lines {
      self.index.exec("UPDATE users SET password = ? WHERE userid = ?", [
        if one.1 == "" {
          Null
        } else {
          Text(one.1)
        },
        Text(one.0),
      ])
    }
  })
  write_passwords(self.index, self.volume)
  self.people = people.n
  say("told of \{people.lines.length()} passwords")
}

///|
/// Something short that differs when an index says something else, other than passwords.
fn digest_of(index : @db.Db) -> String raise {
  @cloud.hex(@cloud.sha256(@utf8.encode(@app.said_in(index))))[:16].to_owned()
}

///|
/// Has an index say what the one in `file` does, while it's in use.
fn adopt(index : @db.Db, file : String) -> Unit raise {
  // (Neither of these can be done in a transaction.)
  index.exec("PRAGMA foreign_keys = OFF", [])
  defer (index.exec("PRAGMA foreign_keys = ON", []) catch { _ => () })
  index.exec("ATTACH ? AS new", [Text(file)])
  defer (index.exec("DETACH new", []) catch { _ => () })
  index.transaction(() => {
    for
      row in index.query(
        "SELECT name FROM new.sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name IN (SELECT name FROM main.sqlite_master WHERE type = 'table')",
        [],
      ) {
      guard row is [Text(table)] else { continue }
      index.exec("DELETE FROM main.\"\{table}\"", [])
      index.exec(
        "INSERT INTO main.\"\{table}\" SELECT * FROM new.\"\{table}\"",
        [],
      )
    }
  })
}

///|
/// The index as it is in the cloud, in a file beside the one that's used.
async fn fetch_beside(source : Source, folder : String) -> String {
  let file = "\{folder}/index.sqlite3"
  @fs.mkdir(folder, recursive=true, allow_exist=true)
  for beside in ["", "-wal", "-shm", "-journal"] {
    if @fs.exists("\{file}\{beside}") {
      @fs.remove("\{file}\{beside}")
    }
  }
  source.fetch("index", folder)
  file
}

///|
/// The index that the admin's machine told of, in a file. What's fetched just after it was replaced may still be the one before.
async fn Events::fetch_told(
  self : Events,
  home : Home,
  index : String,
) -> String {
  for wait = 100, tries = 1 {
    let file = fetch_beside(self.from, "\{self.volume}/renew")
    let has = {
      let new = open_database(file)
      defer new.sql.close()
      digest_of(new)
    }
    if has == index {
      break file
    }
    if tries == 8 {
      // Something else writes it too, or it has changed again, which will be told.
      note(
        "ERROR",
        "the index in the cloud isn't the one that the admin's machine told \{home.host} of: it has \{has}, and not \{index}. It's used as it is",
      )
      break file
    }
    @async.sleep(wait)
    continue @cmp.minimum(wait * 2, 2000), tries + 1
  }
}

///|
/// The index has changed: there are other events, or others may come in. From here on it counts here too, without a start.
async fn Events::renew(self : Events, home : Home, index : String) -> Unit {
  adopt(home.index, self.fetch_told(home, index))
  let now = listed(home.index)
  let gone = self.listed
    .keys()
    .filter(path => {
      path != "demo" && !now.contains(path) && !self.open.contains(path)
    })
    .collect()
  for path in gone {
    self.listed.remove(path)
  }
  for path, event in now {
    self.listed[path] = event
  }
  // Passwords that were changed here may not be in it yet, so they're asked for again.
  home.people = 0
  home.index_told = index
  write_passwords(home.index, self.volume)
  say("the index is new: \{now.length()} events")
}

///|
/// Asks for what's new, for as long as this runs. An answer comes when there's something, or after a while.
async fn Home::follow(self : Home, admin : Admin, events : Events) -> Unit {
  let mut failures = 0
  let mut forgot = false
  for ;; {
    try {
      let version = self.version
      let told = admin.ask(
        "/hosts?host=\{self.host}&after=\{version}&wait=\{WAITING}&people=\{self.people}&index=\{self.index_told}",
      )
      if told.version < version {
        // As if it had been put back to how it was before: its next decisions would be taken for old ones. That doesn't pass
        // by itself, so it's said at once, also if it couldn't be asked just before.
        let why = "it has decided \{told.version} times, and this host knows of \{version}"
        if !forgot {
          forgot = true
          note("ERROR", "the admin's machine has forgotten something: \{why}")
        }
        fail(why)
      }
      forgot = false
      if told.people is Some(people) {
        self.meet(people)
      }
      self.hear(told, all=true)
      if told.index is Some(index) {
        events.renew(self, index)
      }
      if failures > 0 {
        say("the admin's machine answers again")
      }
      failures = 0
    } catch {
      e if @async.is_being_cancelled() => raise e
      e => {
        failures += 1
        if failures == 3 {
          note(
            "ERROR",
            "the admin's machine can't be asked, so this goes on with what it was told: \{e}",
          )
        }
        let wait = self.retry << @cmp.minimum(failures - 1, 5)
        @async.sleep(@cmp.minimum(wait, 10_000).to_int())
      }
    }
  }
}

///|
/// Whether an event is this host's, now.
fn Home::has(self : Home, name : String) -> Bool {
  self.act(name) is Some(Open | Close | Wait | Again)
}

///|
/// Raises why an event can't be asked for here, if it can't.
fn Events::look_out(self : Events, path : String) -> Unit raise {
  guard self.home is Some(home) && path != "demo" else { return }
  match home.act(self.listed[path].name) {
    None if home.admin is None => ()
    Some(Open | Close | Wait | Elsewhere) => ()
    // What's open is of a turn that it had before.
    Some(Again) => if !self.shut(path) { raise Soon }
    Some(Away(host)) => raise At(home.addresses.get(host).unwrap_or(""))
    None | Some(_) => raise Soon
  }
}

///|
fn Events::is_here(self : Events, path : String) -> Bool {
  try self.look_out(path) catch {
    _ => false
  } noraise {
    _ => true
  }
}

///|
/// Has it that an event can only be looked at, or that it can be changed again. SQLite sees to it, whatever asks.
fn Opened::shut_if(self : Opened, shut : Bool) -> Unit raise {
  if self.shut != shut {
    self.site.db.exec(
      "PRAGMA query_only = \{if shut { "ON" } else { "OFF" }}",
      [],
    )
    self.shut = shut
  }
}

///|
/// Closes an event, unless someone is using it. Whether it's closed.
fn Events::shut(self : Events, path : String) -> Bool {
  match self.open.get(path) {
    Some(event) if event.users > 0 => false
    Some(event) => {
      self.open.remove(path)
      event.site.db.sql.close()
      true
    }
    None => true
  }
}

///|
/// What says that nothing was done with what was sent, as the event isn't here now. The front asks again elsewhere.
const NOT_HERE = "X-Event-Not-Here"

///|
/// Tells whoever asked for an event that it's not here: where it is, if that's known. A form isn't sent on, as its page
/// belongs to this address. The judges' app takes the answer for none, and keeps what it has.
async fn elsewhere(
  why : Error,
  asked : Asked,
  request : @http.Request,
  conn : @http.ServerConnection,
) -> Unit {
  let look = request.meth is (Get | Head)
  let (status, headers, text) : (
    Int32,
    Map[@http.CaseInsensitiveString, String],
    String,
  ) = match why {
    At(address) if look && address != "" =>
      (307, { "Location": address + request.path }, "This event has moved.")
    _ if look =>
      (
        503,
        { "Retry-After": "2" },
        "<!DOCTYPE html><meta http-equiv=\"refresh\" content=\"2\"><title>Just a moment</title><p>This event is being moved to another machine. This page comes back by itself in a few seconds.",
      )
    _ =>
      (
        503,
        { "Retry-After": "2" },
        "<!DOCTYPE html><title>Not saved</title><p>This event is being moved to another machine, so what you sent was <b>not saved</b>. Go back in a few seconds, and send it again.",
      )
  }
  headers["Content-Type"] = "text/html; charset=utf-8"
  headers["Cache-Control"] = "no-store"
  headers[NOT_HERE] = "1"
  asked.sent(status, text.length().to_int64())
  conn.send_response(status, "", extra_headers=headers)
  if !(request.meth is Head) {
    conn.write_string(text)
  }
  conn.end_response()
}

///|
/// How many events are dealt with at the same time. Most of it is waiting for the cloud, and whoever uses an event that's
/// to be moved waits for its turn.
const AT_ONCE = 8

///|
/// How it went when an event was last looked at, after this decision about it: when it's looked at again, if it is before
/// there's a new one, and how often it has failed.
priv struct Look {
  version : Int32
  again : Int64?
  failures : Int32
}

///|
/// Does what's to be done about events that are being moved, for as long as this runs. None waits for another.
async fn Events::settle_all(self : Events, home : Home, live : Live?) -> Unit {
  let path_of = (name : String) => {
    for path, event in self.listed {
      if event.name == name {
        return Some(path)
      }
    }
    None
  }
  let looks : Map[String, Look] = Map([])
  let running : Map[String, Unit] = Map([])
  let places = @semaphore.Semaphore(AT_ONCE)
  // Nothing was heard for a while, so it's all looked at again, to be sure.
  let mut all = true
  @async.with_task_group(group => {
    for ;; {
      let now = @async.now()
      let mut soonest = now + PATIENCE
      for name, said in home.said {
        if running.contains(name) ||
          home.act(name) is (None | Some(Open | Wait | Elsewhere | Coming)) {
          continue
        }
        let look = looks.get(name)
        if look is Some({ version, again, .. }) && version == said.version {
          match again {
            Some(at) if at > now => {
              soonest = @cmp.minimum(soonest, at)
              continue
            }
            Some(_) => ()
            None => if !all { continue }
          }
        }
        running[name] = ()
        group.spawn_bg(() => {
          places.acquire()
          defer places.release()
          // What it's told while this goes on is looked at after.
          let version = match home.said.get(name) {
            Some(said) => said.version
            None => 0
          }
          let look : Look = try
            self.settle(home, live, name, path_of(name))
          catch {
            e if @async.is_being_cancelled() => raise e
            e => {
              let failures = match look {
                Some(look) => look.failures + 1
                None => 1
              }
              note("ERROR", "\{name} isn't moved yet, try \{failures}: \{e}")
              let wait = @cmp.minimum(
                home.retry << @cmp.minimum(failures - 1, 5),
                10_000,
              )
              { version, again: Some(@async.now() + wait), failures, }
            }
          } noraise {
            wait =>
              {
                version,
                again: wait.map(wait => @async.now() + wait),
                failures: 0,
              }
          }
          looks[name] = look
          running.remove(name)
          home.stir.signal()
        })
      }
      all = false
      let wait = @cmp.maximum(soonest - @async.now(), 1)
      @async.with_timeout(wait.to_int(), () => home.stir.wait()) catch {
        e if @async.is_being_cancelled() => raise e
        _ => all = soonest == now + PATIENCE
      }
    }
  })
}

///|
/// How soon an event that's in use is looked at again.
const BUSY = 30L

///|
/// Does what's next for one event. If there's more, how long to wait for it.
async fn Events::settle(
  self : Events,
  home : Home,
  live : Live?,
  name : String,
  path : String?,
) -> Int64? {
  match home.act(name) {
    Some(Close) => {
      guard home.dues.get(name) is Some(due) else { return None }
      if due.writing > 0 {
        return Some(BUSY)
      }
      // Nothing waits between these, and nothing changes it from here on.
      if path is Some(path) && self.open.get(path) is Some(event) {
        self.look(event)
        event.shut_if(true)
      }
      let lock = home.lock(name)
      lock.acquire()
      defer lock.release()
      self.send_files(home, due)
      home.clear(name)
      home.report(due, ready=false)
    }
    Some(Load(_) | Newest) => {
      if path is Some(path) && !self.shut(path) {
        return Some(BUSY)
      }
      let lock = home.lock(name)
      lock.acquire()
      defer lock.release()
      home.clear(name)
      // It may have been told something else meanwhile.
      guard home.said.get(name) is Some(said) else { return None }
      let key = match home.act(name) {
        Some(Load(key)) => key
        Some(Newest) => {
          let n = newest(home.cloud, name, said.folder(), 0)
          if n > 0 {
            @cloud.copy(name, said.folder(), n)
          } else {
            said.from
          }
        }
        _ => return Some(BUSY)
      }
      home.load(name, key, turn=said.next_folder(), from=key, n=0)
      guard home.act(name) is Some(Ready) && home.dues.get(name) is Some(due) else {
        return Some(BUSY)
      }
      home.report(due, ready=true)
    }
    // It's to be moved, and was never asked for here, or not since the disk was lost.
    Some(Again) => {
      guard home.said.get(name) is Some({ to, forced: false, last: "", .. }) &&
        to != "" else {
        return None
      }
      if path is Some(path) && !self.shut(path) {
        return Some(BUSY)
      }
      ignore(home.fetch(name))
      Some(1)
    }
    Some(Ready) =>
      match home.dues.get(name) {
        Some(due) => home.report(due, ready=true)
        None => None
      }
    Some(Away(_)) => {
      if live is Some(live) {
        live.leave(name)
      }
      // It was taken by force, perhaps with changes here that nobody has. They're sent now, for the admin's machine to tell of.
      if home.dues.get(name) is Some(due) && due.changed > 0 {
        due.changed = @cmp.minimum(due.changed, @async.now() - home.soon)
        home.ready.signal()
      }
      if path is Some(path) && !self.shut(path) {
        return Some(BUSY)
      }
      None
    }
    _ => None
  }
}

///|
/// Sends songs and other files that are only on this machine's disk. The event can't be moved without them.
async fn Events::send_files(self : Events, home : Home, due : Due) -> Unit {
  let db = open_database(due.file)
  defer db.sql.close()
  let site = { ..self.common, db, }
  if site.unsent().is_empty() {
    return
  }
  if site.cloud is Some(sign) {
    // That they're there is noted in the event, which is a change to it.
    defer home.after(due, true)
    upload(site, sign)
  }
  if !site.unsent().is_empty() {
    fail("it has files that aren't in the cloud")
  }
}

///|
/// Tells the admin's machine how far this is with an event. It answers with what it says of it now.
async fn Home::report(self : Home, due : Due, ready~ : Bool) -> Int64? {
  guard self.admin is Some(admin) && self.said.get(due.name) is Some(said) else {
    return None
  }
  let report : @moving.Report = {
    host: self.host,
    name: due.name,
    version: said.version,
    turn: due.note.turn,
    copy: if ready {
      due.note.from
    } else {
      due.copy()
    },
    ready,
  }
  self.hear(admin.ask("/reports", body=ToJson::to_json(report)), all=false)
  // If that changed nothing, it's said again after a while.
  if self.said.get(due.name) == Some(said) {
    Some(self.retry)
  } else {
    None
  }
}
