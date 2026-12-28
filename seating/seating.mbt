///|
/// Who sits with whom, and where the tables go: `seat` is given everybody, and says what the tables are
/// to be.

///|
/// How many tables there are in a row.
const ACROSS = 8

///|
/// Someone to be seated.
#derive(Eq, Debug)
pub(all) struct Guest {
  id : Int64
  studio : Int64
}

///|
/// A place on the floor plan.
#derive(Eq, Hash, Debug)
pub(all) struct Spot {
  row : Int32
  col : Int32
}

///|
/// Those who are to share a table. `key`: tables whose keys are alike go next to each other.
priv struct Party {
  guests : Array[Guest]
  key : String
}

///|
/// A table to make.
pub(all) struct Table {
  spot : Spot
  number : Int64
  guests : Array[Guest]
}

///|
fn Party::size(self : Party) -> Int32 {
  self.guests.length()
}

///|
/// Their studios, in order of id.
fn studios_of(guests : Array[Guest]) -> Array[Int64] {
  let ids = guests.map(g => g.studio)
  ids.sort()
  ids.dedup()
  ids
}

///|
/// Everybody at tables of `size`. `guests` are in order of studio and name, and `pairs` are the studios
/// that want to be close to each other. `taken` is where the tables are that stay, and `numbers` theirs.
/// `pack`: use as few tables as can be, rather than give each studio its own.
pub fn seat(
  guests : Array[Guest],
  pairs : Array[(Int64, Int64)],
  size : Int32,
  taken : Array[Spot],
  numbers : Array[Int64],
  pack~ : Bool,
) -> Array[Table] {
  let parties = if pack {
    packed(guests, pairs, size)
  } else {
    in_order_of_key(filled_up(by_studio(guests, pairs, size), size))
  }
  let plan = { taken: Map::from_iter(taken.iter().map(s => (s, ()))), }
  let numbers = Map::from_iter(numbers.iter().map(n => (n, ())))
  plan
  .place(parties)
  .map(placed => {
    let (spot, guests) = placed
    let mut number = (spot.row * ACROSS + spot.col + 1).to_int64()
    while numbers.contains(number) {
      number += 1
    }
    numbers[number] = ()
    { spot, number, guests, }
  })
}

// ---- Who sits together ----

///|
/// Studios that are linked, by being paired or by both being paired with others that are.
fn linked(pairs : Array[(Int64, Int64)]) -> Array[Array[Int64]] {
  let groups : Array[Array[Int64]] = []
  for pair in pairs {
    let (a, b) = pair
    let with_ = id => groups.search_by(g => g.contains(id))
    match (with_(a), with_(b)) {
      (Some(i), Some(j)) if i != j => {
        let (first, second) = if i < j { (i, j) } else { (j, i) }
        groups[first].append(groups.remove(second))
      }
      (Some(_), Some(_)) => ()
      (Some(i), None) => groups[i].push(b)
      (None, Some(i)) => groups[i].push(a)
      (None, None) => groups.push(if a == b { [a] } else { [a, b] })
    }
  }
  groups
}

///|
/// The guests by studio, in the order they come.
fn studios_apart(guests : Array[Guest]) -> Array[Array[Guest]] {
  let map : Map[Int64, Array[Guest]] = Map([])
  for g in guests {
    map.get_or_init(g.studio, () => []).push(g)
  }
  map.values().collect()
}

///|
/// Sorts, with those that are equal staying in the order that they're in.
fn[T] put_in_order(list : Array[T], order : (T, T) -> Int32) -> Unit {
  let sorted = list.mapi((i, x) => (i, x))
  sorted.sort_by((a, b) => {
    let by = order(a.1, b.1)
    if by != 0 {
      by
    } else {
      a.0.compare(b.0)
    }
  })
  for i, x in sorted {
    list[i] = x.1
  }
}

///|
/// The largest first. Those of the same size stay in order.
fn[T] largest_first(list : Array[T], size : (T) -> Int32) -> Unit {
  put_in_order(list, (a, b) => size(b).compare(size(a)))
}

///|
/// The event staff (studio 0), who sit by themselves.
fn staff(guests : Array[Guest]) -> Array[Guest] {
  guests.filter(g => g.studio == 0)
}

///|
/// Splits a group over tables of `size`.
fn split(guests : Array[Guest], size : Int32, key : String) -> Array[Party] {
  guests
  .chunks(size)
  .mapi((i, part) => { guests: part.to_owned(), key: "\{key}_\{i}", })
}

///|
/// Each studio at tables of its own, and studios that are linked at tables that they share.
fn by_studio(
  guests : Array[Guest],
  pairs : Array[(Int64, Int64)],
  size : Int32,
) -> Array[Party] {
  let parties = split(staff(guests), size, "event_staff")
  let studios = studios_apart(guests.filter(g => g.studio != 0))
  let seated : Map[Int64, Unit] = Map([])
  for ids in linked(pairs) {
    let together = studios.filter(s => ids.contains(s[0].studio))
    if together.is_empty() {
      continue
    }
    for s in together {
      seated[s[0].studio] = ()
    }
    largest_first(together, s => s.length())
    let count = together.fold(init=0, (n, s) => n + s.length())
    // As many at each table, rather than the last one nearly empty.
    let tables = rounded_up(count, size)
    let each = rounded_up(count, tables)
    let ids = ids.copy()
    ids.sort()
    let key = "component_\{ids.map(id => id.to_string()).join("_")}"
    let mut at : Array[Guest] = []
    let mut made = 0
    let close = () => {
      parties.push({ guests: at, key: "\{key}_\{made}", })
      made += 1
      at = []
    }
    for studio in together {
      let mut left = studio
      while !left.is_empty() {
        // One that doesn't fit in what's left of a table starts another.
        if !at.is_empty() && left.length() > each - at.length() {
          close()
        }
        let room = each - at.length()
        let n = if left.length() < room { left.length() } else { room }
        at.append(left[:n].to_owned())
        left = left[n:].to_owned()
      }
    }
    if !at.is_empty() {
      close()
    }
  }
  for studio in studios {
    if !seated.contains(studio[0].studio) {
      parties.append(split(studio, size, "studio_\{studio[0].studio}"))
    }
  }
  parties
}

///|
fn rounded_up(n : Int32, by : Int32) -> Int32 {
  (n + by - 1) / by
}

///|
/// Tables that aren't full are put together where that fills them, or comes closest to it.
fn filled_up(parties : Array[Party], size : Int32) -> Array[Party] {
  let made = parties.filter(p => p.guests[0].studio == 0)
  let others = parties.filter(p => p.guests[0].studio != 0)
  largest_first(others, p => p.size())
  made.append(others.filter(p => p.size() >= size))
  let small = others.filter(p => p.size() < size)
  while !small.is_empty() {
    let first = small.remove(0)
    let with_ = best_together(small, size - first.size())
    if with_.is_empty() {
      made.push(first)
      continue
    }
    small.retain(p => !with_.iter().any(w => physical_equal(w, p)))
    let guests = [..first.guests]
    for p in with_ {
      guests.append(p.guests)
    }
    let ids = studios_of(guests).map(id => id.to_string()).join("_")
    made.push({ guests, key: "consolidated_\{ids}", })
  }
  made
}

///|
/// Up to four tables whose people leave the fewest of so many seats empty. Three and four are only
/// tried when there are few to choose from.
fn best_together(parties : Array[Party], seats : Int32) -> Array[Party] {
  let sorted = parties.copy()
  put_in_order(sorted, (a, b) => a.size().compare(b.size()))
  let mut best : Array[Party] = []
  let mut empty = seats + 1
  // The smallest, before any two are tried.
  if sorted.get(0) is Some(p) && p.size() <= seats {
    best = [p]
    empty = seats - p.size()
  }
  let consider = (some : Array[Party]) => {
    let left = seats - some.fold(init=0, (n, p) => n + p.size())
    if left >= 0 && left < empty {
      best = some
      empty = left
    }
    empty == 0
  }
  if empty > 0 {
    ignore(any_of(sorted, 2, consider))
  }
  if empty > 2 && sorted.length() <= 8 {
    for n in 3..<=4 {
      if n <= sorted.length() && any_of(sorted, n, consider) {
        break
      }
    }
  }
  best
}

///|
/// Tries each way to choose `n` from a list, in order, until one will do. Returns whether one did.
fn[T] any_of(list : Array[T], n : Int32, will_do : (Array[T]) -> Bool) -> Bool {
  letrec go = (from : Int32, chosen : Array[T]) => {
    if chosen.length() == n {
      return will_do(chosen)
    }
    for i in from..<list.length() {
      if go(i + 1, [..chosen, list[i]]) {
        return true
      }
    }
    false
  }
  go(0, [])
}

///|
/// A key without the number of the table, if it has one.
fn without_last(key : String) -> String {
  match key.rev_find("_") {
    Some(at) if key[at + 1:].iter().all(c => c is ('0'..<='9')) =>
      key[:at].to_owned()
    _ => key
  }
}

///|
/// Brings the tables of a group together, in order.
fn in_order_of_key(parties : Array[Party]) -> Array[Party] {
  let groups : Map[String, Array[Party]] = Map([])
  for p in parties {
    groups.get_or_init(without_last(p.key), () => []).push(p)
  }
  let all = []
  for group in groups.values() {
    put_in_order(group, (a, b) => a.key.lexical_compare(b.key))
    all.append(group)
  }
  all
}

///|
/// Studios, linked or not, that are still to be seated when packing. No more than three from one are
/// ever split up, unless a table is smaller than that.
priv struct Waiting {
  mut guests : Array[Guest]
  can_split : Bool
}

///|
fn Waiting::size(self : Waiting) -> Int32 {
  self.guests.length()
}

///|
/// Fills one table after another.
fn packed(
  guests : Array[Guest],
  pairs : Array[(Int64, Int64)],
  size : Int32,
) -> Array[Party] {
  let parties : Array[Party] = staff(guests)
    .chunks(size)
    .map(part => { guests: part.to_owned(), key: "event_staff", })
  let others = guests.filter(g => g.studio != 0)
  let groups = linked(pairs)
  let waiting = [
      ..groups.map(ids => others.filter(g => ids.contains(g.studio))),
      ..studios_apart(
        others.filter(g => !groups.iter().any(ids => ids.contains(g.studio))),
      ),
    ]
    .filter(guests => !guests.is_empty())
    .map(guests => Waiting::{ guests, can_split: guests.length() > 3, })
  largest_first(waiting, w => w.size())
  let mut at : Array[Guest] = []
  let mut made = 0
  let close = () => {
    if at.is_empty() {
      return
    }
    let key = match studios_of(at) {
      [one] => {
        let before = parties
          .iter()
          .filter(p => studios_of(p.guests) == [one])
          .count()
        "studio_\{one}_\{before}"
      }
      _ => "packed_mixed_\{made}"
    }
    parties.push({ guests: at, key, })
    made += 1
    at = []
  }
  while !waiting.is_empty() {
    if at.length() == size {
      close()
    }
    let next = match next_to_pack(waiting, size - at.length()) {
      [] => {
        close()
        [largest(waiting).unwrap()]
      }
      next => next
    }
    let seats = size - at.length()
    if next.iter().fold(init=0, (n, w) => n + w.size()) <= seats {
      for w in next {
        at.append(w.guests)
        waiting.retain(other => !physical_equal(other, w))
      }
    } else if at.is_empty() || (next[0].can_split && seats >= 2) {
      let one = next[0]
      at.append(one.guests[:seats].to_owned())
      one.guests = one.guests[seats:].to_owned()
    } else {
      close()
    }
  }
  close()
  parties
}

///|
/// The first of the largest.
fn largest(list : Array[Waiting]) -> Waiting? {
  list
  .iter()
  .fold(init=None, (best : Waiting?, w) => {
    match best {
      Some(b) if b.size() >= w.size() => best
      _ => Some(w)
    }
  })
}

///|
/// Who to add to a table with so many seats left: those who fill it, or else leave room for two more,
/// or else fit. If none do, one to be split that leaves at least two, and as few as can be.
fn next_to_pack(waiting : Array[Waiting], seats : Int32) -> Array[Waiting] {
  if waiting.iter().find_first(w => w.size() == seats) is Some(w) {
    return [w]
  }
  if seats > 2 {
    let mut fill : Array[Waiting] = []
    let fills = (some : Array[Waiting]) => {
      let full = some.fold(init=0, (n, w) => n + w.size()) == seats
      if full {
        fill = some
      }
      full
    }
    if any_of(waiting, 2, fills) || any_of(waiting, 3, fills) {
      return fill
    }
  }
  for most in [seats - 2, seats] {
    if largest(waiting.filter(w => w.size() <= most)) is Some(w) {
      return [w]
    }
  }
  let mut best : Waiting? = None
  for w in waiting {
    if w.can_split &&
      w.size() - seats >= 2 &&
      best.map(b => w.size() < b.size()).unwrap_or(true) {
      best = Some(w)
    }
  }
  best.map(w => [w]).unwrap_or([])
}

// ---- Where the tables go ----

///|
priv struct Plan {
  /// Where there are tables already.
  taken : Map[Spot, Unit]
}

///|
/// What tables have in common that are to be placed together. (Two linked studios' tables, and the
/// staff's, are each placed by themselves, in that order; so they're close anyway.)
fn place_key(key : String) -> String {
  let parts = key.split("_").count()
  if (key.has_prefix("component_") && parts > 4) || key.has_prefix("studio_") {
    without_last(key)
  } else {
    key
  }
}

///|
/// A spot for each table: first the linked studios, then the staff, and then the others, with the
/// largest groups first.
fn Plan::place(
  self : Plan,
  parties : Array[Party],
) -> Array[(Spot, Array[Guest])] {
  let map : Map[String, Array[Party]] = Map([])
  for p in parties {
    map.get_or_init(place_key(p.key), () => []).push(p)
  }
  let groups = map
    .iter()
    .map(entry => {
      let (key, list) = entry
      let count = list.fold(init=0, (n, p) => n + p.size())
      let turn = if key.has_prefix("component_") {
        (0, -count)
      } else if key.has_prefix("event_staff") {
        (1, 0)
      } else {
        (2, -count)
      }
      (turn, list)
    })
    .collect()
  put_in_order(groups, (a, b) => a.0.compare(b.0))
  let placed = []
  for group in groups {
    let list = group.1
    let spots = if list.length() > 3 && list[0].key.has_prefix("component_") {
      self.around(list.length())
    } else if list.length() > 3 {
      largest_first(list, p => p.size())
      self.block(list.length())
    } else {
      self.in_a_row(list.length())
    }
    for i, p in list {
      placed.push((spots[i], p.guests))
    }
  }
  placed
}

///|
fn Plan::is_free(self : Plan, spot : Spot) -> Bool {
  spot.row >= 0 &&
  spot.col >= 0 &&
  spot.col < ACROSS &&
  !self.taken.contains(spot)
}

///|
fn Plan::take(self : Plan, spot : Spot) -> Spot {
  self.taken[spot] = ()
  spot
}

///|
/// The first free spot, reading along the rows.
fn Plan::next(self : Plan) -> Spot {
  for i = 0; ; i = i + 1 {
    let spot = { row: i / ACROSS, col: i % ACROSS, }
    if self.is_free(spot) {
      break spot
    }
  }
}

///|
/// So many spots next to each other in a row, if they fit in one, and otherwise the first that are free.
fn Plan::in_a_row(self : Plan, count : Int32) -> Array[Spot] {
  if count > ACROSS {
    return Array::makei(count, _ => self.take(self.next()))
  }
  for row = 0; ; row = row + 1 {
    for col in 0..<=(ACROSS - count) {
      let spots = Array::makei(count, i => { row, col: col + i, })
      if spots.iter().all(s => self.is_free(s)) {
        return spots.map(s => self.take(s))
      }
    }
  }
}

///|
/// So many spots from the first free one, to the right of it and then in the rows below.
fn Plan::block(self : Plan, count : Int32) -> Array[Spot] {
  let start = self.next()
  let spots = []
  for row = start.row; spots.length() < count; row = row + 1 {
    for col in start.col..<ACROSS {
      let spot = { row, col, }
      if spots.length() < count && self.is_free(spot) {
        spots.push(self.take(spot))
      }
    }
  }
  spots
}

///|
/// One spot and the others around it, if there's somewhere with that much room, and otherwise in a row.
fn Plan::around(self : Plan, count : Int32) -> Array[Spot] {
  for row in 0..<=20 {
    for col in 0..<ACROSS {
      let hub = { row, col, }
      if !self.is_free(hub) {
        continue
      }
      let near = [
          (-1, 0),
          (1, 0),
          (0, -1),
          (0, 1),
          (-1, -1),
          (-1, 1),
          (1, -1),
          (1, 1),
        ]
        .map(by => { row: row + by.0, col: col + by.1, })
        .filter(s => self.is_free(s))
      if near.length() >= count - 1 {
        return [hub, ..near[:count - 1]].map(s => self.take(s))
      }
    }
  }
  self.in_a_row(count)
}
