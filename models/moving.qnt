// Moving an event from one host to another. See docs/PLAN.md, "Where an event is, and moving it".
//
// The admin's machine decides who has an event. Each time it goes to another host it has a new turn, and a host only puts
// copies in the cloud in the folder of its own turn, never in the place of another copy. A host does what it was last told.
//
// Here messages are late, lost or out of order, programs stop at any time, and disks are lost. A host that can't be reached is one that
// does nothing for a while, or that isn't told anything. Not here: showcase, the admin's machine being lost, and two failures being unlikely.
module moving {
  type Host = str
  pure val HOSTS: Set[Host] = Set("A", "B")
  pure val NOBODY: Host = ""

  // How far to look.
  pure val CHANGES = 3
  pure val DECISIONS = 7
  pure val LOSSES = 1
  pure val WAITING = 2

  // A copy in the cloud: the n-th of a turn, and the changes that are in it.
  type Copy = { turn: int, n: int, has: Set[int] }
  pure val NONE: Copy = { turn: 0, n: 0, has: Set() }

  // What the admin's machine has decided, and says when it's asked.
  type Said = {
    version: int,  // goes up with every decision, so that an old answer can be told from a new one
    owner: Host, turn: int,
    from: Copy,    // the copy that this turn started from
    to: Host,      // where it's being moved to, or nobody
    next: int,     // that turn's number
    forced: bool,  // without waiting for the owner
    final: Copy    // what the owner put in the cloud after it closed the event
  }

  // What a host has on its disk.
  type Disk = {
    told: Said,       // the last answer
    turn: int,        // whose turn's data this is
    from: Copy,       // the copy that it was loaded from
    copy: Copy,       // the copy that was last fetched or sent
    has: Set[int],    // every change that's in the database
    unsent: bool
  }

  // What a host tells the admin's machine.
  type Report = { host: Host, version: int, turn: int, copy: Copy, ready: bool }

  pure val FIRST: Copy = { turn: 1, n: 0, has: Set() }
  pure val START: Said = { version: 1, owner: "A", turn: 1, from: FIRST, to: NOBODY, next: 0, forced: false, final: NONE }
  pure val EMPTY: Disk = { told: { ...START, version: 0, owner: NOBODY, turn: 0 }, turn: 0, from: NONE, copy: NONE, has: Set(), unsent: false }

  var admin: Said
  // Turns that are over: the copy that the next one started from, and if it was forced.
  var ended: Set[{ turn: int, used: Copy, forced: bool }]
  var disks: Host -> Disk
  var cloud: Set[Copy]
  var answers: Set[{ host: Host, said: Said }]
  var reports: Set[Report]
  // For the rules only: how many changes people have been told were saved, those lost with a disk, and how many disks were.
  var saved: int
  var lost: Set[int]
  var losses: int

  // It may have said that it was ready, lost its disk, and loaded an older copy: so it's not only the turn that has to be the same.
  pure def has_it(disk: Disk): bool = disk.turn == disk.told.turn and disk.from == disk.told.from

  // Changes are only taken by a host that has the event's turn, with nothing said of moving it.
  pure def is_open(host: Host, disk: Disk): bool = disk.told.owner == host and has_it(disk) and disk.told.to == NOBODY

  pure def newest(copies: Set[Copy], turn: int, otherwise: Copy): Copy =
    copies.filter(c => c.turn == turn).fold(otherwise, (best, c) => if (best.turn != turn or c.n > best.n) c else best)

  action init = all {
    admin' = START,
    ended' = Set(),
    disks' = Map("A" -> { told: START, turn: 1, from: FIRST, copy: FIRST, has: Set(), unsent: false }, "B" -> EMPTY),
    cloud' = Set(FIRST),
    answers' = Set(), reports' = Set(),
    saved' = 0, lost' = Set(), losses' = 0
  }

  action hosts_only = all { admin' = admin, ended' = ended }
  action rules_same = all { saved' = saved, lost' = lost, losses' = losses }

  // ---- A host

  action change(host: Host): bool = all {
    is_open(host, disks.get(host)), saved < CHANGES,
    saved' = saved + 1,
    disks' = disks.setBy(host, d => { ...d, has: d.has.union(Set(saved + 1)), unsent: true }),
    hosts_only, cloud' = cloud, answers' = answers, reports' = reports, lost' = lost, losses' = losses
  }

  // Also when the event isn't this host's any more: in the folder of the turn that it was.
  action send(host: Host): bool = {
    val d = disks.get(host)
    val copy = { turn: d.turn, n: if (d.copy.turn == d.turn) d.copy.n + 1 else 1, has: d.has }
    all {
      d.unsent,
      cloud' = cloud.union(Set(copy)),
      disks' = disks.set(host, { ...d, copy: copy, unsent: false }),
      hosts_only, answers' = answers, reports' = reports, rules_same
    }
  }

  action ask(host: Host): bool = all {
    answers.filter(a => a.host == host).size() < WAITING,
    disks.get(host).told != admin,
    answers' = answers.union(Set({ host: host, said: admin })),
    hosts_only, disks' = disks, cloud' = cloud, reports' = reports, rules_same
  }

  // An answer that's older than what's known already is left.
  action hear(host: Host): bool = {
    nondet answer = answers.filter(a => a.host == host).oneOf()
    all {
      answers' = answers.exclude(Set(answer)),
      disks' = disks.setBy(host, d => if (answer.said.version > d.told.version) { ...d, told: answer.said } else d),
      hosts_only, cloud' = cloud, reports' = reports, rules_same
    }
  }

  // The owner has stopped taking changes, and everything it has is in the cloud.
  action closed(host: Host): bool = {
    val d = disks.get(host)
    all {
      d.told.owner == host, has_it(d), d.told.to != NOBODY, not(d.told.forced), d.told.final == NONE,
      not(d.unsent),
      tell({ host: host, version: d.told.version, turn: d.turn, copy: d.copy, ready: false })
    }
  }

  // The host that it's moved to has loaded it.
  action ready(host: Host): bool = {
    val d = disks.get(host)
    all {
      d.told.to == host, d.turn == d.told.next,
      tell({ host: host, version: d.told.version, turn: d.turn, copy: d.copy, ready: true })
    }
  }

  action tell(report: Report): bool = all {
    reports.size() < WAITING, not(report.in(reports)),
    reports' = reports.union(Set(report)),
    hosts_only, disks' = disks, cloud' = cloud, answers' = answers, rules_same
  }

  // Exactly the copy that the owner named. If the move is forced there's none, so it's the newest that can be seen, which might not be the newest that there is.
  // What's on this disk from an earlier turn has to be in the cloud first.
  action load(host: Host): bool = {
    val d = disks.get(host)
    val choice = if (d.told.forced) cloud.filter(c => c.turn == d.told.turn).union(Set(d.told.from))
      else cloud.filter(c => c == d.told.final)
    all {
      d.told.to == host, d.turn != d.told.next, not(d.unsent),
      nondet copy = choice.oneOf()
      keep(host, d.told.next, copy, copy)
    }
  }

  // It's this host's, but it isn't on its disk.
  action load_again(host: Host): bool = {
    val d = disks.get(host)
    all {
      d.told.owner == host, not(has_it(d)), not(d.unsent),
      keep(host, d.told.turn, d.told.from, newest(cloud, d.told.turn, d.told.from))
    }
  }

  action keep(host: Host, turn: int, from: Copy, copy: Copy): bool = all {
    disks' = disks.setBy(host, d => { ...d, turn: turn, from: from, copy: copy, has: copy.has, unsent: false }),
    hosts_only, cloud' = cloud, answers' = answers, reports' = reports, rules_same
  }

  // Starting again with its disk is as if nothing had happened, but for the answers that it was waiting for, which can be lost at any time. This is without it.
  action lose_disk(host: Host): bool = {
    val d = disks.get(host)
    all {
      losses < LOSSES, d != EMPTY,
      losses' = losses + 1,
      lost' = if (d.unsent) lost.union(d.has.exclude(cloud.map(c => c.has).flatten())) else lost,
      disks' = disks.set(host, EMPTY),
      answers' = answers.filter(a => a.host != host),
      hosts_only, cloud' = cloud, reports' = reports, saved' = saved
    }
  }

  action drop: bool = any {
    { nondet answer = answers.oneOf()
      all { answers' = answers.exclude(Set(answer)), reports' = reports, hosts_only, disks' = disks, cloud' = cloud, rules_same } },
    { nondet report = reports.oneOf()
      all { reports' = reports.exclude(Set(report)), answers' = answers, hosts_only, disks' = disks, cloud' = cloud, rules_same } }
  }

  // ---- The admin's machine

  action decide(said: Said): bool = all {
    admin.version < DECISIONS,
    admin' = { ...said, version: admin.version + 1 },
    disks' = disks, cloud' = cloud, answers' = answers, rules_same
  }

  action move(there: Host, forced: bool): bool = all {
    admin.to == NOBODY, there != admin.owner,
    decide({ ...admin, to: there, next: admin.version + 1, forced: forced, final: NONE }),
    ended' = ended, reports' = reports
  }

  action force: bool = all {
    admin.to != NOBODY, not(admin.forced),
    decide({ ...admin, forced: true }),
    ended' = ended, reports' = reports
  }

  action cancel: bool = all {
    admin.to != NOBODY,
    decide({ ...admin, to: NOBODY, next: 0, forced: false, final: NONE }),
    ended' = ended, reports' = reports
  }

  // What's reported of a move that was cancelled, or of another, isn't taken.
  action take: bool = {
    nondet report = reports.oneOf()
    all {
      reports' = reports.exclude(Set(report)),
      if (not(report.ready) and admin.to != NOBODY and admin.owner == report.host and admin.version == report.version) all {
        decide({ ...admin, final: report.copy }),
        ended' = ended
      } else if (report.ready and admin.to == report.host and admin.next == report.turn) all {
        decide({ ...admin, owner: report.host, turn: report.turn, from: report.copy, to: NOBODY, next: 0, forced: false, final: NONE }),
        ended' = ended.union(Set({ turn: admin.turn, used: report.copy, forced: admin.forced }))
      } else all { hosts_only, disks' = disks, cloud' = cloud, answers' = answers, rules_same }
    }
  }

  action step = {
    nondet host = HOSTS.oneOf()
    nondet forced = Set(true, false).oneOf()
    any {
      change(host), send(host), ask(host), hear(host), closed(host), ready(host), load(host), load_again(host), lose_disk(host), drop,
      move(host, forced), force, cancel, take
    }
  }

  // ---- The rules

  // What the event is, as anyone who asks the admin's machine finds it.
  def current: Set[int] = {
    val d = disks.get(admin.owner)
    if (d.turn == admin.turn and d.from == admin.from) d.has else newest(cloud, admin.turn, admin.from).has
  }
  def missing: Set[int] = 1.to(saved).exclude(current).exclude(lost)

  // Copies that nothing was started from, in a turn that's over: the admin's machine can see these for itself, and tells of them.
  def late: Set[Copy] = cloud.filter(c => ended.exists(e => e.turn == c.turn and (e.used.turn != c.turn or c.n > e.used.n)))

  // 1. Changes are taken in one place, unless it was taken from a host by force and that hasn't heard.
  val one_place = HOSTS.forall(h => is_open(h, disks.get(h)) implies
    (h == admin.owner and disks.get(h).turn == admin.turn) or ended.exists(e => e.turn == disks.get(h).turn and e.forced))

  // 2. A move that wasn't forced loses nothing.
  val nothing_lost = missing == Set() or ended.exists(e => e.forced)

  // 3. After one that was, whatever's missing is in a copy that will be told of, or is still to be sent by a host that has it.
  val nothing_silent = missing.forall(c =>
    late.exists(copy => c.in(copy.has)) or HOSTS.exists(h => disks.get(h).unsent and c.in(disks.get(h).has)))

  // 4. No copy is ever put in the place of another.
  val copies_stay = cloud.forall(a => cloud.forall(b => (a.turn == b.turn and a.n == b.n) implies a == b))

  val rules = one_place and nothing_lost and nothing_silent and copies_stay

  // ---- That things do happen (each of these is to be seen)
  val moved = ended.exists(e => not(e.forced) and e.used.has != Set())
  val moved_back = admin.owner == "A" and admin.turn > 1
  val came_late = late.exists(c => not(c.has.subseteq(current)))
  val two_places = HOSTS.forall(h => is_open(h, disks.get(h)))
}
