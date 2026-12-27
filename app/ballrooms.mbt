///|
/// Couples dancing at once, by ballroom. One without a name is the only one.
type Floors[T] = Array[(String?, Array[T])]

///|
/// How many ballrooms couples rotate through, for the settings that do.
fn rotating(setting : Int64) -> Int32? {
  match setting {
    3 | 4 => Some(2)
    5 => Some(3)
    6 => Some(4)
    _ => None
  }
}

///|
/// `assign_rooms`, for the settings that need only the heat itself. `stored`: the ballroom saved with
/// the heat.
fn[T] floors(
  setting : Int64,
  all : Array[T],
  couple : (T) -> Couple,
  stored : (T) -> String?,
) -> Floors[T] {
  if all.all(x => couple(x).heat.category == Some("Solo")) {
    [(None, all)]
  } else if all.all(x => stored(x) is Some(_)) {
    by_room(all, stored)
  } else if setting == 2 {
    // Leaders who are students have a ballroom to themselves.
    let students = x => is_student(couple(x).lead)
    [
      (Some("A"), all.filter(x => !students(x))),
      (Some("B"), all.filter(students)),
    ]
  } else {
    [(None, all)]
  }
}

///|
/// Splits them up by room, in order of its name.
fn[T] by_room(all : Array[T], room : (T) -> String?) -> Floors[T] {
  let rooms : Map[String?, Array[T]] = Map([])
  for x in all {
    rooms.get_or_init(room(x), () => []).push(x)
  }
  let list = rooms.iter().to_array()
  list.stable_sort_by((a, b) => {
    a.0.unwrap_or("").lexical_compare(b.0.unwrap_or(""))
  })
  list
}

///|
fn[T] Array::stable_sort_by(self : Array[T], order : (T, T) -> Int32) -> Unit {
  let list = self.mapi((i, x) => (i, x))
  list.sort_by((a, b) => {
    let o = order(a.1, b.1)
    if o != 0 {
      o
    } else {
      a.0.compare(b.0)
    }
  })
  for i, x in list {
    self[i] = x.1
  }
}

///|
/// Where the couples of a heat dance when the ballrooms rotate.
fn Site::rotated(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  number : Double,
) -> Floors[Couple] raise {
  self.placed_in(event, agenda, Map([(number, ())])).get(number).unwrap_or([])
}

///|
/// Where the couples of some heats dance, by number. When the ballrooms rotate, that takes the agenda
/// up to those heats: `generate_agenda`. Heats are taken in blocks, each ending where the order of
/// dances starts over. In a block everyone has a home ballroom, kept from the block before where it
/// can be, and each heat's couples are placed by their dancers' homes.
fn Site::placed_in(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  wanted : Map[Double, Unit],
) -> Map[Double, Floors[Couple]] raise {
  let (all, everyone) = couples(self.db, "number <> 0", [])
  let heats : Map[Double, Array[Couple]] = Map([])
  for c in all {
    heats.get_or_init(c.number().abs(), () => []).push(c)
  }
  let numbers = heats.keys().to_array()
  numbers.sort()
  let multis : Array[@rows.Multi] = @rows.select(self.db, "", [])
  let rotation = {
    event,
    everyone,
    home: Map([]),
    block: 0L,
    waiting: [],
    placed: Map([]),
    wanted,
  }
  let mut last_dance : Int64? = None
  // Open and closed heats of a dance in one category stay in it whichever they are.
  let mut current = match
    self.db.value(
      "SELECT id FROM (SELECT id, \"order\" AS o FROM categories UNION ALL SELECT -1, \"order\" FROM cat_extensions) ORDER BY o LIMIT 1",
      [],
    ) {
    Integer(id) => Some(id)
    _ => None
  }
  for n in numbers {
    if rotation.placed.length() == wanted.length() {
      break
    }
    let couples = heats.get(n).unwrap_or([])
    couples.stable_sort_by((a, b) => {
      [
        a.heat.dance_id.compare(b.heat.dance_id),
        a.lead.back.unwrap_or(0).compare(b.lead.back.unwrap_or(0)),
        a.lead.type_.unwrap_or("").lexical_compare(b.lead.type_.unwrap_or("")),
      ]
      .iter()
      .find_first(o => o != 0)
      .unwrap_or(0)
    })
    let first = couples[0]
    let dance = agenda.dances.get(first.heat.dance_id)
    let mut category = agenda.place(first.placed()).map(p => p.category)
    if category != current &&
      event.heat_range_cat == Some(1) &&
      first.heat.category != Some("Solo") &&
      dance is Some(d) &&
      d.open_category_id == d.closed_category_id &&
      d.open_category_id == current {
      category = current
    }
    current = category
    let category = category.bind(id => agenda.categories.get(id))
    let setting = category.bind(c => c.ballrooms).unwrap_or(event.ballrooms)
    guard rotating(setting) is Some(rooms) else {
      rotation.flush()
      last_dance = None
      if wanted.contains(n) {
        rotation.placed[n] = floors(setting, couples, c => c, c => {
          c.heat.ballroom
        })
      }
      continue
    }
    let order = dance.bind(d => d.order)
    if !rotation.waiting.is_empty() &&
      last_dance is Some(last) &&
      order is Some(order) &&
      order < last {
      rotation.flush()
    }
    last_dance = order
    let most = match category.bind(c => c.max_heat_size) {
      Some(most) => Some(most)
      None => event.max_heat_size
    }
    let cap = most.map(most => share_of(most.to_int(), rooms))
    // Each dance of a multi-dance counts, so its dancers weigh more.
    let children = if first.heat.category == Some("Multi") {
      multis.filter(m => m.parent_id == first.heat.dance_id).length()
    } else {
      0
    }
    for _ in 0..<(if children > 0 { children } else { 1 }) {
      rotation.waiting.push({ couples, rooms, cap, number: n, })
    }
  }
  rotation.flush()
  rotation.placed
}

///|
/// A fair share, rounded up.
fn share_of(n : Int32, rooms : Int32) -> Int32 {
  (n + rooms - 1) / rooms
}

///|
/// A heat waiting for the end of its block.
priv struct Waiting {
  couples : Array[Couple]
  rooms : Int32
  /// The most couples a ballroom may have.
  cap : Int32?
  number : Double
}

///|
priv struct Rotation {
  event : @rows.Event
  everyone : Everyone
  /// Each person's ballroom in the last block they danced in.
  home : Map[Int64, String]
  mut block : Int64
  waiting : Array[Waiting]
  /// The heats this is for, and where their couples ended up once they have.
  wanted : Map[Double, Unit]
  placed : Map[Double, Floors[Couple]]
}

///|
fn letters(rooms : Int32) -> Array[String] {
  Array::makei(rooms, i => ('A'.to_int() + i).unsafe_to_char().to_string())
}

///|
/// The two dancers, without the placeholder for nobody.
fn Couple::dancers(self : Couple) -> Array[Int64] {
  [self.entry.lead_id, self.entry.follow_id].filter(id => id != 0)
}

///|
/// The end of a block: `flush_block`.
fn Rotation::flush(self : Rotation) -> Unit {
  guard self.waiting is [first, ..] else { return }
  let rooms = letters(first.rooms)
  let homes = self.homes(rooms)
  for heat in self.waiting {
    if self.wanted.contains(heat.number) && !self.placed.contains(heat.number) {
      self.placed[heat.number] = self.place(heat, homes, rooms)
    }
  }
  for person, room in homes {
    self.home[person] = room
  }
  self.block += 1
  self.waiting.clear()
}

///|
/// Everyone's ballroom for a block: `assign_home_ballrooms`.
fn Rotation::homes(
  self : Rotation,
  rooms : Array[String],
) -> Map[Int64, String] {
  // Which heats each person is in, in the order they first appear; and how often couples dance together.
  let heats : Map[Int64, Array[Int32]] = Map([])
  let pairs : Map[(Int64, Int64), Int32] = Map([])
  for i, heat in self.waiting {
    for c in heat.couples {
      let dancers = c.dancers()
      for person in dancers {
        let list = heats.get_or_init(person, () => [])
        if list.last() != Some(i) {
          list.push(i)
        }
      }
      if dancers is [a, b] {
        let pair = if a < b { (a, b) } else { (b, a) }
        pairs[pair] = pairs.get(pair).unwrap_or(0) + 1
      }
    }
  }
  let weight = person => heats.get(person).map(l => l.length()).unwrap_or(0)
  let homes : Map[Int64, String] = Map([])
  let load : Map[String, Int32] = Map([])
  let counts = self.waiting.map(_ => Array::make(rooms.length(), 0))
  let index = room => rooms.search(room).unwrap_or(0)
  let put = (person, room) => {
    if homes.get(person) is Some(old) {
      load[old] = load.get(old).unwrap_or(0) - weight(person)
      for i in heats.get(person).unwrap_or([]) {
        counts[i][index(old)] -= 1
      }
    }
    homes[person] = room
    load[room] = load.get(room).unwrap_or(0) + weight(person)
    for i in heats.get(person).unwrap_or([]) {
      counts[i][index(room)] += 1
    }
  }
  // The widest gap between ballrooms in any of a person's heats, were they to dance in this one.
  let gap = (person, room) => {
    let mut widest = 0
    for i in heats.get(person).unwrap_or([]) {
      let after = counts[i].mapi((r, n) => {
        if homes.get(person) == Some(rooms[r]) {
          n - 1
        } else {
          n
        }
      })
      after[index(room)] += 1
      widest = @cmp.maximum(widest, spread(after))
    }
    widest
  }
  // First, those whose studio prefers a ballroom.
  for person, _ in heats {
    let studio = self.everyone.people
      .get(person)
      .bind(p => p.studio_id)
      .bind(id => self.everyone.studios.get(id))
    if studio is Some({ ballroom: Some(room), .. }) && rooms.contains(room) {
      put(person, room)
    }
  }
  // Then those who were in one of these before, the busiest first, unless it's getting too full.
  let total = heats.keys().map(weight).fold(init=0, (a, b) => a + b)
  let full = total.to_double() / rooms.length().to_double() * 1.3
  let before = heats
    .keys()
    .filter(p => !homes.contains(p) && self.home.contains(p))
    .to_array()
  before.stable_sort_by((a, b) => weight(b).compare(weight(a)))
  for person in before {
    let room = self.home.get(person).unwrap_or("")
    if rooms.contains(room) &&
      (load.get(room).unwrap_or(0) + weight(person)).to_double() <= full {
      put(person, room)
    }
  }
  // Everyone else, where it keeps their heats most even.
  let rest = heats.keys().filter(p => !homes.contains(p)).to_array()
  rest.sort_by((a, b) => {
    let o = weight(b).compare(weight(a))
    if o != 0 {
      o
    } else {
      a.compare(b)
    }
  })
  for person in rest {
    let score = room => (gap(person, room), load.get(room).unwrap_or(0))
    let best = rooms.iter().map(score).minimum().unwrap_or((0, 0))
    let tied = rooms.filter(room => score(room) == best)
    let turn = (person + self.block) % tied.length().to_int64()
    put(person, tied[turn.to_int()])
  }
  // Last, partners kept apart: the one with fewer heats joins the other, if that leaves no heat more
  // than two out of balance.
  let apart = pairs
    .iter()
    .filter(p => homes.get(p.0.0) != homes.get(p.0.1))
    .to_array()
  apart.stable_sort_by((a, b) => b.1.compare(a.1))
  for p in apart {
    let (a, b) = p.0
    let (mover, stayer) = if weight(a) >= weight(b) { (b, a) } else { (a, b) }
    guard homes.get(stayer) is Some(room) && homes.get(mover) != Some(room) else {
      continue
    }
    if gap(mover, room) <= 2 {
      put(mover, room)
    }
  }
  homes
}

///|
fn spread(counts : Array[Int32]) -> Int32 {
  let most = counts.iter().maximum().unwrap_or(0)
  most - counts.iter().minimum().unwrap_or(0)
}

///|
/// The ballrooms of one heat as they fill up.
priv struct Filling {
  rooms : Array[String]
  held : Map[String, Int32]
  cap : Int32
}

///|
fn Filling::count(self : Filling, room : String) -> Int32 {
  self.held.get(room).unwrap_or(0)
}

///|
fn Filling::add(self : Filling, room : String) -> Unit {
  self.held[room] = self.count(room) + 1
}

///|
fn Filling::has_space(self : Filling, room : String) -> Bool {
  self.count(room) < self.cap
}

///|
/// Puts a heat's couples in ballrooms: `assign_heat_with_homes`.
fn Rotation::place(
  self : Rotation,
  heat : Waiting,
  homes : Map[Int64, String],
  rooms : Array[String],
) -> Floors[Couple] {
  let couples = heat.couples
  let own = (c : Couple) => c.heat.ballroom.filter(room => !@web.is_blank(room))
  let fair = share_of(
    couples.filter(c => own(c) is None).length(),
    rooms.length(),
  )
  let filling : Filling = {
    rooms,
    held: Map([]),
    cap: match heat.cap {
      Some(cap) => @cmp.minimum(cap, fair)
      None => fair
    },
  }
  let rooms_of : Map[Int64, String] = Map([])
  let put = (c : Couple, room) => {
    rooms_of[c.heat.id] = room
    filling.add(room)
  }
  // Those given a ballroom by hand count before anyone else is placed.
  for c in couples {
    if own(c) is Some(room) {
      put(c, room)
    }
  }
  // Several dances at once are different competitions: each stays together.
  let several = couples.any(c => c.heat.dance_id != couples[0].heat.dance_id)
  if !several {
    self.place_contested(
      couples.filter(c => own(c) is None),
      homes,
      filling,
      put,
    )
  }
  let dance_room : Map[Int64, String] = Map([])
  for c in couples {
    if rooms_of.contains(c.heat.id) {
      continue
    }
    let room = match dance_room.get(c.heat.dance_id) {
      Some(room) if several => room
      _ => {
        let studio = c.studio
          .bind(s => s.ballroom)
          .filter(room => !@web.is_blank(room) && filling.has_space(room))
        match studio {
          Some(room) => room
          None =>
            match home(c, homes) {
              Some(room) if filling.has_space(room) => room
              _ => filling.emptiest(c.entry.id, self.block)
            }
        }
      }
    }
    put(c, room)
    dance_room[c.heat.dance_id] = room
  }
  by_room(couples, c => rooms_of.get(c.heat.id)).map(floor => {
    (floor.0, together(floor.1, self.event))
  })
}

///|
/// Which of the dancers' homes a couple goes to. A student stays put rather than a professional, and
/// otherwise whoever was entered first.
fn home(c : Couple, homes : Map[Int64, String]) -> String? {
  let (lead, follow) = (
    homes.get(c.entry.lead_id),
    homes.get(c.entry.follow_id),
  )
  if lead is None {
    follow
  } else if follow is None {
    lead
  } else if is_student(c.lead) != is_student(c.follow) {
    if is_student(c.lead) {
      lead
    } else {
      follow
    }
  } else if c.entry.lead_id < c.entry.follow_id {
    lead
  } else {
    follow
  }
}

///|
/// The ballroom with the fewest couples; those that tie take turns by entry and block.
fn Filling::emptiest(self : Filling, entry : Int64, block : Int64) -> String {
  let open = self.rooms.filter(room => self.has_space(room))
  let open = if open.is_empty() { self.rooms } else { open }
  let least = open.iter().map(room => self.count(room)).minimum().unwrap_or(0)
  let tied = open.filter(room => self.count(room) == least)
  tied[((entry + block) % tied.length().to_int64()).to_int()]
}

///|
/// Puts couples judged against one another in the same ballroom, the largest groups first, where most
/// of them are at home. One is split only when it doesn't fit.
fn Rotation::place_contested(
  self : Rotation,
  couples : Array[Couple],
  homes : Map[Int64, String],
  filling : Filling,
  put : (Couple, String) -> Unit,
) -> Unit {
  let groups : Map[String, Array[Couple]] = Map([])
  for c in couples {
    if c.contested(self.event) is Some(key) {
      groups.get_or_init(key, () => []).push(c)
    }
  }
  let groups = groups.iter().filter(g => g.1.length() > 1).to_array()
  groups.sort_by((a, b) => {
    let o = b.1.length().compare(a.1.length())
    if o != 0 {
      o
    } else {
      a.0.lexical_compare(b.0)
    }
  })
  for group in groups {
    let at_home = room => {
      group.1
      .iter()
      .flat_map(c => c.dancers().iter())
      .filter(id => homes.get(id) == Some(room))
      .count()
    }
    let mut left = group.1[:]
    while !left.is_empty() {
      let open = filling.rooms.filter(room => filling.has_space(room))
      let rank = room => {
        if open.is_empty() {
          (0, filling.count(room))
        } else {
          (-at_home(room), filling.count(room))
        }
      }
      let choices = if open.is_empty() { filling.rooms } else { open }
      let best = choices.iter().map(rank).minimum().unwrap_or((0, 0))
      let room = choices
        .iter()
        .find_first(room => rank(room) == best)
        .unwrap_or("A")
      let space = filling.cap - filling.count(room)
      let take = if space > 0 && space < left.length() {
        space
      } else {
        left.length()
      }
      for c in left[:take] {
        put(c, room)
      }
      left = left[take:]
    }
  }
}

///|
/// Lists couples judged against one another next to each other, each group where its first was.
fn together(couples : Array[Couple], event : @rows.Event) -> Array[Couple] {
  let first : Map[(Int64, String), Int32] = Map([])
  let list = couples.mapi((i, c) => {
    let at = match c.contested(event) {
      Some(key) => first.get_or_init((c.heat.dance_id, key), () => i)
      None => i
    }
    (at, c)
  })
  list.stable_sort_by((a, b) => a.0.compare(b.0))
  list.map(x => x.1)
}
