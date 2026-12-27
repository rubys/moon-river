///|
/// When someone can dance, if it's not all the time: until a moment, or from then on.
priv struct Limited {
  id : Int64
  until : Bool
  time : Moment
}

///|
fn Limited::can(self : Limited, at : Moment) -> Bool {
  if self.until {
    at < self.time
  } else {
    at > self.time
  }
}

///|
/// Everyone who isn't there all the time.
fn Site::limited(self : Site) -> Array[Limited] raise {
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE available IS NOT NULL ORDER BY id",
    [],
  )
  people.filter_map(p => {
    guard p.available is Some(text) &&
      text is ['<' | '>' as when, .. moment] &&
      @web.cut(moment.to_owned(), "T") is (day, Some(clock)) &&
      day_number(day) is Some(day) &&
      agenda_time(clock) is Some(time) else {
      return None
    }
    Some({ id: p.id, until: when == '<', time: day * DAY + time, })
  })
}

///|
/// A heat and who has to be there for it.
priv struct Attended {
  id : Int64
  was : Double
  mut number : Double
  kind : String
  dance : Int64
  category : Int64?
  people : Array[Int64]
}

///|
fn Attended::has(self : Attended, person : Limited) -> Bool {
  self.people.contains(person.id)
}

///|
/// Everyone who's on the floor in each formation, by its heat.
fn Site::on_floor(self : Site) -> Map[Int64, Array[Int64]] raise {
  let formations : Map[Int64, Array[Int64]] = Map([])
  for
    r in self.db.query(
      "SELECT s.heat_id, f.person_id FROM formations f JOIN solos s ON s.id = f.solo_id WHERE f.on_floor ORDER BY f.id",
      [],
    ) {
    if (r[0].int(), r[1].int()) is (Some(heat), Some(person)) {
      formations.get_or_init(heat, () => []).push(person)
    }
  }
  formations
}

///|
/// With heats ordered by availability: a rank for each, with those of people who leave early first,
/// by when they do, and of those who come late last. The others are in no order.
fn Site::earliness(self : Site) -> ((Booking) -> Int32) raise {
  let limited = Map::from_iter(self.limited().iter().map(p => (p.id, p)))
  let formations = self.on_floor()
  b => {
    let there = [
      b.lead.id,
      b.follow.id,
      ..formations.get(b.heat.id).unwrap_or([]),
    ].filter_map(id => limited.get(id))
    let leaves = there.filter(p => p.until).map(p => p.time % DAY / 60)
    match leaves.iter().minimum() {
      Some(minutes) => minutes.to_int()
      None if !there.is_empty() => 20_000
      None => 10_000 + (self.deal)(100)[0]
    }
  }
}

///|
/// Moves heats to when the people in them are there. First, a heat changes places with another of the
/// same dance; then couples whose heat is still at a wrong time join one that has room. What's left
/// has no number, but for solos, which stay.
fn Site::make_available(self : Site, size : (Int64?) -> Int32) -> Unit raise {
  let people = self.limited()
  if people.is_empty() {
    return
  }
  let agenda = agenda(self.db)
  let formations = self.on_floor()
  let step = (change : (Array[Attended], (Limited, Double) -> Bool) -> Unit) => {
    let times = self.timetable()
    if !times.starts.is_empty() {
      let heats : Array[Attended] = self
        .bookings(agenda)
        .map(b => {
          let number = b.heat.number.unwrap_or(0)
          {
            id: b.heat.id,
            was: number,
            number,
            kind: b.kind(),
            dance: b.dance.id,
            category: b.category,
            people: [
              b.lead.id,
              b.follow.id,
              ..formations.get(b.heat.id).unwrap_or([]),
            ],
          }
        })
      change(heats, (p, number) => {
        times.heat_starts.get(number) is Some(at) && p.can(at)
      })
      for heat in heats {
        self.set_number(heat.id, heat.was, heat.number)
      }
    }
  }
  step((heats, can) => swap_heats(heats, people, can))
  step((heats, can) => join_heats(heats, people, can, size))
  step((heats, can) => {
    for heat in heats {
      if heat.number > 0 &&
        heat.kind != "Solo" &&
        people.any(p => heat.has(p) && !can(p, heat.number)) {
        heat.number = 0
      }
    }
  })
}

///|
/// Has heats at a wrong time change places with others of the same dance, those of whoever has the
/// fewest choices first (`exchange_heats`). Without one to change with, a heat loses its number.
fn swap_heats(
  heats : Array[Attended],
  people : Array[Limited],
  can : (Limited, Double) -> Bool,
) -> Unit {
  let numbers : Map[Double, Unit] = Map([])
  for heat in heats {
    numbers[heat.number] = ()
  }
  let settled : Map[Double, Unit] = Map([])
  let problems : Array[(Int32, Double, Attended, Limited)] = []
  for person in people {
    let choices = numbers.keys().filter(n => can(person, n)).count()
    for heat in heats {
      if heat.number > 0 && heat.has(person) {
        if can(person, heat.number) {
          settled[heat.number] = ()
        } else {
          problems.push((choices, heat.number, heat, person))
        }
      }
    }
  }
  problems.stable_sort_by((a, b) => (a.0, a.1).compare((b.0, b.1)))
  // What it does for everyone if those in a heat and in another change places.
  let score = (from : Double, to : Double) => {
    let mut score = 0
    for p in people {
      let (now, then) = (can(p, from), can(p, to))
      let gain = if now == then { 0 } else if then { 10 } else { -10 }
      if heats.any(h => h.number == from && h.has(p)) {
        score += gain
      }
      if heats.any(h => h.number == to && h.has(p)) {
        score -= gain
      }
    }
    score
  }
  for problem in problems {
    let (_, from, heat, person) = problem
    let choices : Map[Double, Int32] = Map([])
    for h in heats {
      if h.kind == heat.kind &&
        h.dance == heat.dance &&
        h.number > 0 &&
        h.number != from &&
        !settled.contains(h.number) &&
        !choices.contains(h.number) &&
        can(person, h.number) {
        choices[h.number] = score(from, h.number)
      }
    }
    match choices.values().maximum() {
      Some(best) => {
        let to = choices
          .iter()
          .find_first(c => c.1 == best)
          .map(c => c.0)
          .unwrap_or(from)
        for h in heats {
          if h.number == from {
            h.number = to
          } else if h.number == to {
            h.number = from
          }
        }
        settled[to] = ()
      }
      None if heat.kind != "Solo" => heat.number = 0
      None => ()
    }
  }
}

///|
/// Has couples whose heat is at a wrong time, or who have none, join the first heat of the same dance
/// that has room when they're there (`rescue_individual_heats`).
fn join_heats(
  heats : Array[Attended],
  people : Array[Limited],
  can : (Limited, Double) -> Bool,
  size : (Int64?) -> Int32,
) -> Unit {
  let stuck = heats.filter(h => h.number == 0 && people.any(p => h.has(p)))
  for person in people {
    for heat in heats {
      if heat.number > 0 &&
        heat.has(person) &&
        !can(person, heat.number) &&
        !stuck.any(h => h.id == heat.id) {
        stuck.push(heat)
      }
    }
  }
  for heat in stuck {
    if heat.kind == "Solo" {
      continue
    }
    let there = people.filter(p => heat.has(p))
    let mut best : Double? = None
    for h in heats {
      if h.kind == heat.kind &&
        h.dance == heat.dance &&
        h.number > 0 &&
        best.map(n => h.number < n).unwrap_or(true) &&
        there.all(p => can(p, h.number)) {
        let others = heats.filter(o => o.number == h.number)
        if others.length() < size(heat.category) &&
          !others.any(o => o.people.any(id => heat.people.contains(id))) {
          best = Some(h.number)
        }
      }
    }
    if best is Some(number) {
      heat.number = number
    }
  }
}
