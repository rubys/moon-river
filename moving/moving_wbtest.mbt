// The admin's machine and three hosts, with these functions, as in models/moving.qnt: messages are late, lost and out of order,
// disks are lost, and moves are forced and cancelled, by chance. The model's rules are looked at after every step.

///|
priv struct Host {
  name : String
  mut said : Said
  mut disk : Disk?
  /// Every change that's in its database, and the copy it last sent or fetched.
  mut has : Array[Int32]
  mut copy : String
}

///|
priv struct World {
  mut seed : UInt32
  mut admin : Said
  mut version : Int32
  hosts : Array[Host]
  cloud : Map[String, Array[Int32]]
  answers : Array[(Host, Said)]
  reports : Array[Report]
  mut saved : Int32
  lost : Map[Int32, Unit]
  /// Turns that were ended by force, and the copy that was used.
  forced : Map[String, String]
  /// What was seen to happen.
  seen : Map[String, Int32]
}

///|
fn World::random(self : World, limit : Int32) -> Int32 {
  self.seed = self.seed * 1103515245 + 12345
  ((self.seed >> 16) % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn World::saw(self : World, what : String) -> Unit {
  self.seen[what] = self.seen.get(what).unwrap_or(0) + 1
}

///|
/// The last copy in a folder, and `otherwise` if there's none.
fn World::newest(
  self : World,
  folder : String,
  otherwise : String,
) -> (String, Int32) {
  let mut n = 0
  while self.cloud.contains("\{folder}/\{n + 1}") {
    n += 1
  }
  (if n == 0 { otherwise } else { "\{folder}/\{n}" }, n)
}

///|
fn World::load(
  self : World,
  host : Host,
  turn : String,
  from : String,
  copy : String,
) -> Unit {
  host.disk = Some({ turn, from, unsent: false, })
  host.copy = copy
  host.has = self.cloud[copy].copy()
}

///|
fn World::send(self : World, host : Host) -> Unit {
  guard host.disk is Some(disk) && disk.unsent else { return }
  let (_, n) = self.newest(disk.turn, "")
  let copy = "\{disk.turn}/\{n + 1}"
  self.cloud[copy] = host.has.copy()
  host.copy = copy
  host.disk = Some({ ..disk, unsent: false, })
}

///|
fn Host::act(self : Host) -> Act {
  self.said.act(self.name, self.disk)
}

///|
/// Something that `host` might do now.
fn World::work(self : World, host : Host) -> Unit {
  match (host.act(), host.disk) {
    (Open, Some(disk)) => {
      self.saved += 1
      host.has.push(self.saved)
      host.disk = Some({ ..disk, unsent: true, })
    }
    (Close, Some({ unsent: false, turn, .. })) =>
      self.reports.push({
        host: host.name,
        name: "x",
        version: host.said.version,
        turn,
        copy: host.copy,
        ready: false,
      })
    (Ready, Some(disk)) =>
      self.reports.push({
        host: host.name,
        name: "x",
        version: host.said.version,
        turn: disk.turn,
        copy: disk.from,
        ready: true,
      })
    // What's here of an earlier turn is sent before it's written over.
    (Again | Load(_) | Newest | Close, Some({ unsent: true, .. })) =>
      self.send(host)
    (Again, _) => {
      let said = host.said
      let (copy, _) = self.newest(said.folder(), said.from)
      self.load(host, said.folder(), said.from, copy)
      self.saw("loaded again")
    }
    (Load(copy), _) => self.load(host, host.said.next_folder(), copy, copy)
    (Newest, _) => {
      let said = host.said
      let (last, n) = self.newest(said.folder(), said.from)
      // What the cloud lists can be out of date.
      let copy = if n > 0 && self.random(4) == 0 {
        match self.random(n) {
          0 => said.from
          n => "\{said.folder()}/\{n}"
        }
      } else {
        last
      }
      self.load(host, said.next_folder(), copy, copy)
    }
    _ => ()
  }
}

///|
fn World::decide(self : World) -> Unit {
  let version = self.version + 1
  let to = ["a", "b", "c"][self.random(3)]
  let said = try {
    match self.random(8) {
      0 => self.admin.force(version)
      1 => self.admin.cancel(version)
      n => self.admin.move_to(to, version, forced=n == 2)
    }
  } catch {
    _ => return
  }
  self.version = version
  self.admin = said
}

///|
fn World::take(self : World) -> Unit {
  let report = self.reports.remove(self.random(self.reports.length()))
  let before = self.admin
  guard before.take(report, self.version + 1) is Some(said) else {
    self.saw("a report left")
    return
  }
  self.version += 1
  self.admin = said
  if report.ready {
    self.saw(if before.forced { "moved by force" } else { "moved" })
    if before.forced {
      self.forced[before.folder()] = report.copy
    }
  }
}

///|
/// Which copy of a turn this is, or 0 if it's of another.
fn number(copy : String, turn : String) -> Int32 {
  match copy.strip_prefix("\{turn}/") {
    Some(n) => n.iter().fold(init=0, (all, c) => all * 10 + c.to_int() - 48)
    None => 0
  }
}

///|
/// The model's rules. The last is that `cloud` never has a copy put twice, which `send` sees to.
fn World::check(self : World) -> Unit raise {
  let owner = self.hosts
    .iter()
    .find_first(h => h.name == self.admin.owner)
    .unwrap()
  for host in self.hosts {
    if host.act() is Open && host.disk is Some(disk) {
      if host.name != self.admin.owner || disk.turn != self.admin.folder() {
        self.saw("open in two places")
        assert_true(self.forced.contains(disk.turn))
      }
    }
  }
  let current = if owner.disk is Some(disk) &&
    disk.turn == self.admin.folder() &&
    disk.from == self.admin.from {
    owner.has
  } else {
    self.cloud[self.newest(self.admin.folder(), self.admin.from).0]
  }
  for change in 1..<=self.saved {
    if current.contains(change) || self.lost.contains(change) {
      continue
    }
    // Only after a move by force, and then it's told of: in a copy that nothing was started from, or still to be sent.
    self.saw("missing, and told of")
    let mut late = false
    for copy, has in self.cloud {
      for turn, used in self.forced {
        if has.contains(change) && number(copy, turn) > number(used, turn) {
          late = true
        }
      }
    }
    let waiting = self.hosts
      .iter()
      .any(h => h.disk is Some({ unsent: true, .. }) && h.has.contains(change))
    assert_true(late || waiting)
  }
}

///|
test "the model's rules hold, whatever happens" {
  let seen : Map[String, Int32] = Map([])
  for run in 1..<=20000 {
    let first = start("x", "a", "db/x")
    let host = (name : String) => {
      name,
      said: { ..first, version: 0, owner: "", },
      disk: None,
      has: [],
      copy: "",
    }
    let world : World = {
      seed: run.reinterpret_as_uint() * 7919,
      admin: first,
      version: 1,
      hosts: [host("a"), host("b"), host("c")],
      cloud: Map([("db/x", [])]),
      answers: [],
      reports: [],
      saved: 0,
      lost: Map([]),
      forced: Map([]),
      seen,
    }
    // Some runs decide often, and some leave time for things to be finished.
    let often = 10 + world.random(60)
    for _ in 0..<150 {
      let host = world.hosts[world.random(3)]
      match world.random(100) {
        n if n < 30 => world.work(host)
        n if n < 42 => world.send(host)
        n if n < 60 =>
          if host.said != world.admin {
            world.answers.push((host, world.admin))
          }
        n if n < 78 =>
          if !world.answers.is_empty() {
            let (host, said) = world.answers.remove(
              world.random(world.answers.length()),
            )
            if said.version > host.said.version {
              host.said = said
            }
          }
        n if n < 92 => if !world.reports.is_empty() { world.take() }
        92 => if !world.reports.is_empty() { ignore(world.reports.pop()) }
        93 | 94 | 95 =>
          // Its disk is lost, and what it was told.
          if host.disk is Some(disk) {
            if disk.unsent {
              for change in host.has {
                if !world.cloud.values().any(has => has.contains(change)) {
                  world.lost[change] = ()
                }
              }
              world.saw("changes lost with a disk")
            }
            host.disk = None
            host.has = []
            host.said = { ..first, version: 0, owner: "", }
            // The program ended with it, and what it was waiting for.
            world.answers.retain(answer => !physical_equal(answer.0, host))
          }
        _ => if world.random(100) < often { world.decide() }
      }
      world.check()
    }
  }
  // Rules that hold say little if nothing happened.
  for
    what in [
      "moved", "moved by force", "a report left", "loaded again", "open in two places",
      "missing, and told of", "changes lost with a disk",
    ] {
    guard seen.get(what) is Some(n) && n > 100 else {
      fail("\{what}: \{seen.get(what).unwrap_or(0)} times")
    }
  }
}

///|
/// The hole that the model found: too rare to wait for.
test "a host only opens with the copy that it's told" {
  let said = start("x", "a", "db/x").move_to("b", 2, forced=true)
  let disk = (from : String) => Some({ turn: "2-b", from, unsent: false, })
  assert_true(said.act("b", None) is Newest)
  assert_true(said.act("b", disk("1-a/2")) is Ready)
  // It says so, and its disk is lost. What it finds next is older, and then its first message arrives.
  let report : Report = {
    host: "b",
    name: "x",
    version: 2,
    turn: "2-b",
    copy: "1-a/2",
    ready: true,
  }
  guard said.take(report, 3) is Some(said) else { fail("not taken") }
  assert_true(said.act("b", disk("1-a/1")) is Again)
  assert_true(said.act("b", disk("1-a/2")) is Open)
  assert_true(said.act("a", disk("1-a/2")) is Away("b"))
}

///|
test "what can't be decided" {
  let said = start("x", "a", "db/x")
  let why = (f : () -> Said raise Refused) => {
    try f() catch {
      Refused(why) => why
    } noraise {
      _ => "fine"
    }
  }
  assert_eq(why(() => said.move_to("a", 2, forced=false)), "it's there already")
  assert_eq(why(() => said.cancel(2)), "it isn't being moved")
  assert_eq(why(() => said.force(2)), "it isn't being moved")
  let moving = said.move_to("b", 2, forced=false)
  assert_eq(moving.next_folder(), "2-b")
  assert_eq(
    why(() => moving.move_to("c", 3, forced=false)),
    "it's being moved to b already",
  )
  assert_eq(why(() => moving.force(3).force(4)), "that's been said already")
  assert_eq(
    why(() => start("y", "", "db/y").move_to("a", 2, forced=true)),
    "it's showcase's, which can't hand it over yet",
  )
}

///|
test "as it's sent and kept" {
  let said = start("2027-alpha", "a", "db/2027-alpha.sqlite3").move_to(
    "b",
    12,
    forced=false,
  )
  let text = ToJson::to_json(said).stringify()
  assert_eq(
    text, "{\"name\":\"2027-alpha\",\"version\":12,\"owner\":\"a\",\"turn\":1,\"from\":\"db/2027-alpha.sqlite3\",\"to\":\"b\",\"next\":12,\"forced\":false,\"last\":\"\"}",
  )
  let again : Said = @json.from_json(@json.parse(text))
  assert_true(again == said)
}
