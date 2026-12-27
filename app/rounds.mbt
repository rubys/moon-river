///|
/// Someone's heat, to be given a number.
priv struct Booking {
  heat : @rows.Heat
  entry : @rows.Entry
  lead : @rows.Person
  follow : @rows.Person
  dance : @rows.Dance
  solo : @rows.Solo?
  /// No student is in it.
  pro : Bool
  /// The category of the agenda it's in, whichever part of that.
  category : Int64?
  /// The place of its dance, which the copies of a dance that's split share.
  order : Double
}

///|
fn Booking::kind(self : Booking) -> String {
  self.heat.category.unwrap_or("")
}

///|
/// Whether these can't be danced at once: someone's in both, or wants to avoid someone in the other.
/// It's enough for one of the two to say so.
fn Booking::clashes(self : Booking, other : Booking) -> Bool {
  let avoids = (a : @rows.Person, b : @rows.Person) => {
    a.exclude_id == Some(b.id) || b.exclude_id == Some(a.id)
  }
  for a in [self.lead, self.follow] {
    for b in [other.lead, other.follow] {
      if (a.id == b.id && a.id != 0) || avoids(a, b) {
        return true
      }
    }
  }
  false
}

///|
/// What's scheduled as one: a heat, or in blocks, a couple's heats of a category, one after another.
priv struct Piece {
  heats : Array[Booking]
  block : Bool
  /// What they're sorted by: the dance's place, open or closed and so on, and then what the order of
  /// heats asks for.
  order : Double
  kind : Int32
  rank : Int32
}

///|
fn Piece::first(self : Piece) -> Booking {
  self.heats[0]
}

///|
fn Piece::is_solo(self : Piece) -> Bool {
  self.first().kind() == "Solo"
}

///|
/// Whether it could ever be danced along with this one.
fn Piece::matches(self : Piece, first : Piece) -> Bool {
  self.order == first.order && self.kind == first.kind && !self.is_solo()
}

///|
/// Those that share a number, or with blocks, a run of them.
priv struct Group {
  pieces : Array[Piece]
}

///|
fn Group::new() -> Group {
  { pieces: [], }
}

///|
fn Group::size(self : Group) -> Int32 {
  self.pieces.length()
}

///|
fn Group::category(self : Group) -> Int64? {
  self.pieces.get(0).bind(m => m.first().category)
}

///|
/// What keeps heats apart, from the event's settings.
priv struct Limits {
  level : Int64
  age : Int64
  /// The most couples in a heat, by category.
  size : (Int64?) -> Int32
}

///|
/// No limit.
const ANY = 9999

///|
/// Adds it if it can be danced with everyone who's there.
fn Group::add(
  self : Group,
  piece : Piece,
  limits : Limits,
  size : Int32,
) -> Bool {
  if self.pieces.is_empty() {
    self.pieces.push(piece)
    return true
  }
  let new = piece.first()
  let near = (a : Int64, b : Int64, most : Int64) => (a - b).abs() <= most
  let fits = self.size() < size &&
    piece.matches(self.pieces[0]) &&
    !self.pieces[0].is_solo() &&
    new.category == self.category() &&
    self.pieces.all(m => {
      let there = m.first()
      near(new.entry.level_id, there.entry.level_id, limits.level) &&
      near(new.entry.age_id, there.entry.age_id, limits.age) &&
      !new.clashes(there)
    })
  if fits {
    self.pieces.push(piece)
  }
  fits
}

///|
fn Group::remove(self : Group, piece : Piece) -> Unit {
  self.pieces.retain(m => !physical_equal(m, piece))
}

///|
/// How many more heats this group would take with the piece in it. A run has one for each dance.
fn Group::added(self : Group, piece : Piece) -> Int32 {
  let there = self.pieces.iter().flat_map(m => m.heats.iter()).to_array()
  piece.heats
  .filter(h => !there.any(t => t.dance.order == h.dance.order))
  .length()
}

///|
/// Where a piece is.
priv struct Placement {
  piece : Piece
  mut group : Group
}

///|
/// Takes it from its group to another that has room for it.
fn Placement::move_to(
  self : Placement,
  target : Group,
  limits : Limits,
  size : Int32,
) -> Bool {
  if !target.add(self.piece, limits, size) {
    return false
  }
  self.group.remove(self.piece)
  self.group = target
  true
}

///|
/// Sorted by dance and kind, whichever comes first, and then by what puts like with like.
fn sort_members(all : Array[Piece], kinds_apart : Bool) -> Unit {
  all.sort_by((a, b) => {
    let (x, y) = (a.first(), b.first())
    let order = a.order.compare(b.order)
    let kind = a.kind.compare(b.kind)
    let rest = [
      a.rank.compare(b.rank),
      x.entry.level_id.compare(y.entry.level_id),
      x.entry.age_id.compare(y.entry.age_id),
      x.heat.id.compare(y.heat.id),
    ]
    let first = if kinds_apart { [kind, order] } else { [order, kind] }
    [..first, ..rest].iter().find_first(o => o != 0).unwrap_or(0)
  })
}

///|
/// Puts everyone in heats, given in the order to take them: a dance at a time, as many heats of it as
/// that takes. `how` is the event's order of heats.
fn rounds(
  all : Array[Piece],
  how : String,
  limits : Limits,
  deal : (Int32) -> Array[Int32],
) -> Array[Group] {
  let groups : Array[Group] = []
  let mut at = 0
  while at < all.length() {
    let first = all[at]
    let start = at
    at += 1
    while at < all.length() && all[at].matches(first) {
      at += 1
    }
    let these = all[start:at].to_owned()
    let (placed, heats) = match how {
      "B" => fill_blocks(these, limits)
      _ => fill_heats(these, how, limits, deal)
    }
    // A dance can be in several categories, each with its own size.
    let size = (group : Group) => (limits.size)(group.category())
    let sizes : Array[Int32] = []
    for group in heats {
      if !sizes.contains(size(group)) {
        sizes.push(size(group))
      }
    }
    let ordered : Array[Group] = []
    for most in sizes {
      let theirs = placed.filter(p => size(p.group) == most)
      let list = heats.filter(g => size(g) == most)
      if how != "B" {
        rebalance(theirs, list, limits, most)
      }
      if how is ("D" | "R") {
        merge_singles(theirs, list, limits, most)
      }
      ordered.append(list)
    }
    groups.append(ordered.rev().filter(g => g.size() > 0))
  }
  groups
}

///|
/// Fills one heat after another with whoever fits. The last heat is first in the list.
fn fill_heats(
  pieces : Array[Piece],
  how : String,
  limits : Limits,
  deal : (Int32) -> Array[Int32],
) -> (Array[Placement], Array[Group]) {
  let mut waiting = pieces.mapi((i, piece) => (i, piece))
  if how == "D" {
    // Those whose dancers have the most to dance go first, as they're the hardest to place.
    let busy : Map[Int64, Int32] = Map([])
    let dancers = (m : Piece) => {
      [m.first().lead.id, m.first().follow.id].filter(id => id != 0)
    }
    for m in pieces {
      for id in dancers(m) {
        busy[id] = busy.get(id).unwrap_or(0) + 1
      }
    }
    let load = m => {
      dancers(m).fold(init=0, (n, id) => n + busy.get(id).unwrap_or(0))
    }
    waiting.stable_sort_by((a, b) => load(b.1).compare(load(a.1)))
  }
  let heats : Array[Group] = []
  let placed : Array[(Int32, Placement)] = []
  let done = Array::make(pieces.length(), false)
  while placed.length() < pieces.length() {
    let group = Group::new()
    heats.insert(0, group)
    if how == "R" {
      waiting = deal(waiting.length()).map(i => waiting[i])
    }
    for x in waiting {
      if !done[x.0] && group.add(x.1, limits, ANY) {
        done[x.0] = true
        placed.push((x.0, { piece: x.1, group, }))
      }
    }
  }
  if !(how is ("D" | "R")) {
    placed.sort_by((a, b) => a.0.compare(b.0))
  }
  (placed.map(p => p.1), heats)
}

///|
/// Puts each block in the run that it makes least longer, or else in the fullest of those.
fn fill_blocks(
  pieces : Array[Piece],
  limits : Limits,
) -> (Array[Placement], Array[Group]) {
  let runs : Array[Group] = []
  let placed : Array[Placement] = []
  for piece in pieces {
    let choices = runs.map(run => (run.added(piece), -run.size(), run))
    choices.stable_sort_by((a, b) => (a.0, a.1).compare((b.0, b.1)))
    let found = choices
      .iter()
      .find_first(c => c.2.add(piece, limits, (limits.size)(c.2.category())))
    let group = match found {
      Some(c) => c.2
      None => {
        let run = Group::new()
        ignore(run.add(piece, limits, ANY))
        runs.insert(0, run)
        run
      }
    }
    placed.push({ piece, group, })
  }
  (placed, runs)
}

///|
/// Evens out the heats of a dance, and keeps them to their size, adding heats where that takes more.
fn rebalance(
  placed : Array[Placement],
  heats : Array[Group],
  limits : Limits,
  most : Int32,
) -> Unit {
  if most <= 0 {
    return
  }
  while heats.length() * most < placed.length() {
    heats.insert(0, Group::new())
  }
  let floor = placed.length() / heats.length()
  let ceiling = share_of(placed.length(), heats.length())
  for p in placed.rev() {
    for target in heats {
      if physical_equal(target, p.group) {
        break
      }
      if target.size() < ceiling &&
        target.size() < p.group.size() &&
        p.move_to(target, limits, most) {
        break
      }
    }
  }
  for target in heats.filter(g => g.size() < floor) {
    for p in placed {
      if p.group.size() >= most &&
        p.move_to(target, limits, most) &&
        target.size() >= most {
        break
      }
    }
  }
  // Heats were filled without a limit. What's over it goes where there's room, or in a new one.
  for source in heats.filter(g => g.size() > most) {
    for p in placed.filter(p => physical_equal(p.group, source)) {
      if source.size() <= most {
        break
      }
      let mut moved = false
      for target in heats {
        if !physical_equal(target, source) && p.move_to(target, limits, most) {
          moved = true
          break
        }
      }
      if !moved {
        let new = Group::new()
        heats.insert(0, new)
        ignore(p.move_to(new, limits, most))
      }
    }
  }
}

///|
/// Puts couples who'd be alone on the floor together, or has someone from another heat join them.
fn merge_singles(
  placed : Array[Placement],
  heats : Array[Group],
  limits : Limits,
  most : Int32,
) -> Unit {
  if most <= 1 {
    return
  }
  let singles = () => heats.filter(g => g.size() == 1)
  let pair = () => {
    let alone = singles()
    for i, target in alone {
      for source in alone[i + 1:] {
        let p = placed.iter().find_first(p => physical_equal(p.group, source))
        if p is Some(p) && p.move_to(target, limits, most) {
          return true
        }
      }
    }
    false
  }
  while pair() {

  }
  let join = () => {
    for target in singles() {
      for p in placed {
        if !physical_equal(p.group, target) &&
          p.group.size() > 2 &&
          p.move_to(target, limits, most) {
          return true
        }
      }
    }
    false
  }
  while join() {

  }
  heats.retain(g => g.size() > 0)
}

///|
/// Spreads the heats of each dance over a category, so that they alternate.
fn intermixed(groups : Array[Group]) -> Array[Group] {
  let dances : Map[(String, Double), Array[Group]] = Map([])
  for group in groups {
    let first = group.pieces[0]
    let kind = [
        "Closed", "Open", "Solo", "Multi", "Pro Closed", "Pro Open", "Pro Solo",
        "Pro Multi",
      ]
      .get(first.kind)
      .unwrap_or("?")
    dances.get_or_init((kind, first.first().order), () => []).push(group)
  }
  let most = dances.values().map(list => list.length()).maximum().unwrap_or(1)
  let offset = 0.5 / (most + 1).to_double()
  let places : Array[(Int32, String, Double, Group)] = []
  for key, list in dances {
    let parts = list.length().to_double() + 1.0
    for i, group in list {
      let at = (i.to_double() + 1.0) / parts
      let slot = ((at - offset) / offset / 2.0).to_int()
      places.push((slot, key.0, key.1, group))
    }
  }
  places.stable_sort_by((a, b) => {
    [a.0.compare(b.0), a.1.lexical_compare(b.1), a.2.compare(b.2)]
    .iter()
    .find_first(o => o != 0)
    .unwrap_or(0)
  })
  places.map(p => p.3)
}

///|
/// Heats of the parts of one competition, or of competitions danced to the same music, that are
/// danced at once.
priv struct Packed {
  heats : Array[Piece]
  couples : String?
}

///|
fn Packed::takes(self : Packed, heats : Array[Piece], most : Int32) -> Bool {
  self.heats.length() + heats.length() <= most &&
  heats.all(a => self.heats.all(b => !a.first().clashes(b.first())))
}

///|
/// Dances the parts of a competition at once where they fit. A part stays in one heat, as its couples
/// are judged against one another, and only goes with parts for the same kind of couples.
fn pack(
  run : Array[Group],
  most : Int32,
  couples : Map[Int64, String?],
) -> Array[Group] {
  let packed : Array[Packed] = []
  for group in run {
    let kind = couples.get(group.pieces[0].first().dance.id).unwrap_or(None)
    let found = packed
      .iter()
      .find_first(p => p.couples == kind && p.takes(group.pieces, most))
    match found {
      Some(p) => p.heats.append(group.pieces)
      None => packed.push({ heats: group.pieces.copy(), couples: kind, })
    }
  }
  // Then even them out, a part at a time.
  let parts = packed.map(p => {
    let parts : Map[Int64, Array[Piece]] = Map([])
    for m in p.heats {
      parts.get_or_init(m.first().dance.id, () => []).push(m)
    }
    parts
  })
  let even = () => {
    let by_size = Array::makei(packed.length(), i => i)
    by_size.stable_sort_by((a, b) => {
      packed[b].heats.length().compare(packed[a].heats.length())
    })
    let (from, to) = (by_size[0], by_size[by_size.length() - 1])
    let (large, small) = (packed[from], packed[to])
    if large.heats.length() - small.heats.length() <= 1 ||
      large.couples != small.couples {
      return false
    }
    for dance, part in parts[from] {
      let left = large.heats.length() - part.length()
      let joined = small.heats.length() + part.length()
      if joined <= left + 1 && small.takes(part, most) {
        large.heats.retain(m => !part.any(p => physical_equal(p, m)))
        small.heats.append(part)
        parts[to][dance] = part
        parts[from].remove(dance)
        return true
      }
    }
    false
  }
  while even() {

  }
  packed.filter(p => !p.heats.is_empty()).map(p => { pieces: p.heats, })
}
