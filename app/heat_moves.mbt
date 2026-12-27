///|
/// What's sent to the agenda's page after something moved: the section that asked, which is the only
/// one the page has, and the buttons. If that section has joined another, it's the one the heat is
/// in now.
fn Site::show_moved(
  self : Site,
  request : @web.Request,
  heat : Int64?,
  done : Changed,
) -> Answer raise {
  let event = self.event()
  let broadcasts = self.heats_changed(event, done, self.any_scores())
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return { ..self.redirect(self.heats_path()), broadcasts, }
  }
  let times = self.timetable()
  let sections = self.heats_sections(event, times)
  let asked = request.params.get("id").filter(id => !@web.is_blank(id))
  let number = match heat {
    Some(id) => {
      let heat : @rows.Heat = find(self.db, id)
      Some(number_of_heat(heat).abs())
    }
    None => None
  }
  let section = match
    sections.iter().find_first(s => Some(s.dom_id()) == asked) {
    Some(section) => Some(section)
    None => sections.iter().find_first(s => number is Some(n) && s.has(n))
  }
  let target = match asked {
    Some(_) => asked
    None => section.map(s => s.dom_id())
  }
  let updates : Array[Broadcast] = []
  if target is Some(target) {
    updates.push(
      match section {
        Some(section) =>
          {
            stream: "",
            action: "replace",
            target,
            content: heats_section(
              self,
              self.shown_section(event, times, section),
            ),
          }
        None =>
          { stream: "", action: "remove", target, content: @web.escaped(""), }
      },
    )
  }
  updates.push({
    stream: "",
    action: "replace",
    target: "renumber",
    content: heats_buttons(self, self.heats_buttons(event)),
  })
  {
    response: {
      ..updates[0].response(),
      body: updates.map(u => u.markup()).join(""),
    },
    broadcasts,
  }
}

///|
/// Moves a heat or a couple that was dragged onto another. A heat is named by its number, with a
/// minus sign, and a couple by its heat's id. With the shift key, a heat's couples join those of the
/// other.
fn Site::heat_drop(self : Site, request : @web.Request) -> Answer raise {
  let named = name => request.params.get(name).unwrap_or("")
  let number = (text : String) => {
    match text {
      ['-', .. number] => cast_number(number.to_owned()).unwrap_or(0)
      _ => {
        let heat : @rows.Heat = find(self.db, id_of(text))
        number_of_heat(heat)
      }
    }
  }
  let (source, target) = (named("source"), named("target"))
  let to = number(target)
  if !(source is ['-', ..]) {
    let was : @rows.Heat = find(self.db, id_of(source))
    self.db.transaction(() => {
      ignore(@rows.update(self.db, was, { ..was, number: Some(to), }))
      self.start_parts()
    })
    return self.show_moved(request, Some(was.id), {
      total: None,
      numbered: true,
      scored: false,
    })
  }
  let from = number(source)
  if !(named("shift") is ("true" | "1")) {
    return self.move_heat(request, from, to)
  }
  let heats : Array[@rows.Heat] = @rows.select(
    self.db,
    "WHERE number = ? ORDER BY id",
    [Real(from)],
  )
  self.db.transaction(() => {
    for heat in heats {
      ignore(@rows.update(self.db, heat, { ..heat, number: Some(to), }))
    }
    self.start_parts()
  })
  self.show_moved(request, heats.last().map(h => h.id), {
    total: None,
    numbered: !heats.is_empty(),
    scored: false,
  })
}

///|
/// Gives one heat another number, or all of them numbers without gaps.
fn Site::heats_renumber(self : Site, request : @web.Request) -> Answer raise {
  let number = name => request.params.get(name).bind(cast_number).unwrap_or(0)
  if request.params.get("before") is Some(_) {
    self.move_heat(request, number("before"), number("after"))
  } else {
    self.close_gaps()
  }
}

///|
/// Moves a heat to a number. If that's another's, those from one to the other move over by one.
/// Scratched couples move along with their heat, and stay scratched.
fn Site::move_heat(
  self : Site,
  request : @web.Request,
  before : Double,
  after : Double,
) -> Answer raise {
  let (all, _) = couples(self.db, "abs(number) BETWEEN ? AND ?", [
    Real(@cmp.minimum(before, after)),
    Real(@cmp.maximum(before, after)),
  ])
  let at = (c : Couple) => c.number().abs()
  let numbers : Array[Double] = []
  for c in all {
    if !numbers.contains(at(c)) {
      numbers.push(at(c))
    }
  }
  numbers.sort()
  let source = match all.iter().find_first(c => c.number() == before) {
    Some(c) => Some(c)
    None => all.iter().find_first(c => at(c) == before)
  }
  guard before > 0 && after > 0 && source is Some(source) else {
    return self.show_moved(request, None, {
      total: None,
      numbered: false,
      scored: false,
    })
  }
  let to : Map[Double, Double] = Map([(before, after)])
  if numbers.contains(after) {
    for i, n in numbers {
      if n != before {
        to[n] = numbers[if before < after { i - 1 } else { i + 1 }]
      }
    }
  }
  self.db.transaction(() => {
    for c in all {
      if to.get(at(c)) is Some(new) {
        self.set_number(
          c.heat.id,
          c.number(),
          if c.number() < 0 {
            -new
          } else {
            new
          },
        )
      }
    }
    let agenda = agenda(self.db)
    let categories : Map[Int64?, Unit] = Map([])
    for c in all {
      if c.solo is Some(_) {
        categories[agenda.category(c.placed()).map(c => c.id)] = ()
      }
    }
    self.order_solos(agenda, categories)
    self.start_parts()
  })
  self.show_moved(request, Some(source.heat.id), {
    total: None,
    numbered: true,
    scored: false,
  })
}

///|
/// Gives the solos of these categories the order they have on the agenda, which is the one Redo goes
/// by. They share the places they have between them.
fn Site::order_solos(
  self : Site,
  agenda : Agenda,
  categories : Map[Int64?, Unit],
) -> Unit raise {
  if categories.is_empty() {
    return
  }
  let (all, _) = couples(self.db, "category = 'Solo' AND number <> 0", [])
  let all = all.filter(c => c.solo is Some(_))
  for category, _ in categories {
    let solos = all.filter(c => {
      agenda.category(c.placed()).map(c => c.id) == category
    })
    let key = (c : Couple) => (c.number().abs(), order_of(c), c.heat.id)
    solos.sort_by((a, b) => key(a).compare(key(b)))
    let places = solos.map(order_of)
    places.sort()
    for i, c in solos {
      if c.solo is Some(solo) && solo.order != Some(places[i]) {
        ignore(@rows.update(self.db, solo, { ..solo, order: Some(places[i]), }))
      }
    }
  }
}

///|
/// Removes what was scratched, and entries without any heats. Returns whether a score went with one.
fn Site::remove_scratched(self : Site) -> Bool raise {
  let ids = sql => self.db.query(sql, []).filter_map(r => r[0].int())
  let scored = destroy(
    self.db,
    "heats",
    ids("SELECT id FROM heats WHERE number < 0"),
  )
  ignore(
    destroy(
      self.db,
      "entries",
      ids(
        "SELECT id FROM entries WHERE id NOT IN (SELECT entry_id FROM heats WHERE entry_id IS NOT NULL)",
      ),
    ),
  )
  scored
}

///|
/// The Renumber button: 1, 2, 3 and so on, without what was scratched.
fn Site::close_gaps(self : Site) -> Answer raise {
  let (scored, count) = self.db.transaction(() => {
    let scored = self.remove_scratched()
    let mut count = 0
    let numbers = self.db.query(
      "SELECT DISTINCT number FROM heats WHERE number > 0 ORDER BY number",
      [],
    )
    let to : Map[Double, Double] = Map([])
    for i, r in numbers {
      let was = r[0].real().unwrap_or(0)
      to[was] = i.to_double() + 1
      if to[was] != was {
        count += 1
      }
    }
    for r in self.db.query("SELECT id, number FROM heats WHERE number > 0", []) {
      if (r[0].int(), r[1].real()) is (Some(id), Some(was)) {
        self.set_number(id, was, to.get(was).unwrap_or(was))
      }
    }
    self.start_parts()
    (scored, count)
  })
  let done : Changed = { total: None, numbered: count > 0, scored, }
  {
    ..self.redirect(self.heats_path(), notice="\{count} heats renumbered."),
    broadcasts: self.heats_changed(self.event(), done, self.any_scores()),
  }
}

///|
/// The Clean button: removes scratched heats, and leaves the numbers of the others.
fn Site::heats_clean(self : Site) -> Answer raise {
  let count = self.db.count("SELECT count(*) FROM heats WHERE number < 0", [])
  let scored = self.db.transaction(() => {
    let scored = self.remove_scratched()
    self.start_parts()
    scored
  })
  let what = if count == 1 { "scratched heat" } else { "scratched heats" }
  {
    ..self.redirect(self.heats_path(), notice="\{count} \{what} removed."),
    broadcasts: if scored {
      [self.score_update()]
    } else {
      []
    },
  }
}

///|
/// The Undo button: heats get the numbers they had when the agenda was last locked.
fn Site::heats_undo(self : Site) -> Answer raise {
  let count = self.db.transaction(() => {
    let count = self.db.count(
      "SELECT count(*) FROM heats WHERE prev_number <> number",
      [],
    )
    self.db.exec(
      "UPDATE heats SET number = prev_number WHERE prev_number <> number",
      [],
    )
    if count > 0 {
      // Solos had the order that they have on the agenda then.
      let agenda = agenda(self.db)
      let (solos, _) = couples(self.db, "category = 'Solo'", [])
      self.order_solos(
        agenda,
        Map::from_iter(
          solos
          .iter()
          .map(c => (agenda.category(c.placed()).map(c => c.id), ())),
        ),
      )
    }
    self.start_parts()
    count
  })
  self.redirect(
    self.heats_path(),
    notice="\{heats_text(count.to_int())} undone.",
  )
}

///|
/// Scratches a heat, or restores it. One that was never scheduled is removed.
fn Site::heat_destroy(
  self : Site,
  id : Int64,
  return_to : String?,
  primary : String?,
) -> Answer raise {
  let heat : @rows.Heat = find(self.db, id)
  let number = number_of_heat(heat)
  let (what, done) = if number != 0 {
    ignore(@rows.update(self.db, heat, { ..heat, number: Some(-number), }))
    (
      if number < 0 {
        "restored"
      } else {
        "scratched"
      },
      ({ total: None, numbered: true, scored: false, } : Changed),
    )
  } else {
    let scored = self.db.transaction(() => {
      let heats = self.db.count(
        "SELECT count(*) FROM heats WHERE entry_id = ?",
        [Integer(heat.entry_id)],
      )
      if heats == 1 {
        destroy(self.db, "entries", [heat.entry_id])
      } else {
        destroy(self.db, "heats", [id])
      }
    })
    ("removed", { total: None, numbered: false, scored, })
  }
  let to = match return_to.bind(own_page) {
    Some(path) => path
    None =>
      match primary {
        Some(id) => self.person_path(self.primary(id).id)
        None => self.heats_path()
      }
  }
  {
    ..self.redirect(to, status=303, notice="Heat was successfully \{what}."),
    broadcasts: self.heats_changed(self.event(), done, self.any_scores()),
  }
}

///|
/// The Schedule button, once the agenda is locked: puts heats without a number in existing ones of
/// the same kind and dance, where there's room and everyone can. Those of the closest level come
/// first.
fn Site::schedule_late(self : Site) -> Answer raise {
  let event = self.event()
  let (placed, left) = self.db.transaction(() => {
    let (late, _) = couples(self.db, "number = 0", [])
    let agenda = agenda(self.db)
    let starts = self.timetable().heat_starts
    let limited = self.limited()
    let scored = Map::from_iter(
      self.db
      .query(
        "SELECT DISTINCT h.number FROM scores s JOIN heats h ON h.id = s.heat_id WHERE coalesce(s.value, s.good, s.bad) IS NOT NULL",
        [],
      )
      .iter()
      .filter_map(r => r[0].real().map(n => (n, ()))),
    )
    let mut placed = 0
    for c in late {
      let place = self.place_for(event, agenda, c, starts, limited, scored)
      if place is Some(number) {
        let ballroom = match self.ballrooms_in(event, agenda, c, whole=false) {
          2 => Some(if is_student(c.lead) { "B" } else { "A" })
          _ => c.heat.ballroom
        }
        ignore(
          @rows.update(self.db, c.heat, {
            ..c.heat,
            number: Some(number),
            ballroom,
          }),
        )
        placed += 1
      }
    }
    self.judge_late(event)
    (placed, late.length() - placed)
  })
  let notice = if left == 0 {
    "\{placed} heats scheduled"
  } else if placed == 0 {
    "no heats scheduled"
  } else {
    "\{placed} heats scheduled; \{left} heats not scheduled"
  }
  let done : Changed = { total: None, numbered: placed > 0, scored: false, }
  {
    ..self.redirect(self.heats_path(), notice~),
    broadcasts: self.heats_changed(event, done, self.any_scores()),
  }
}

///|
/// The number of a heat that a couple can join, which has no scores yet (`scored`: those that do).
fn Site::place_for(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  c : Couple,
  starts : Map[Double, Moment],
  limited : Array[Limited],
  scored : Map[Double, Unit],
) -> Double? raise {
  // A solo has the floor to itself.
  if c.heat.category == Some("Solo") {
    return None
  }
  let size = match agenda.category(c.placed()).bind(c => c.max_heat_size) {
    Some(most) => Some(most)
    None => event.max_heat_size
  }
  let choices = self.db.query(
    "SELECT h.number, count(*) FROM heats h JOIN entries e ON e.id = h.entry_id WHERE h.dance_id = ? AND h.category IS ? AND h.number > 0 GROUP BY h.number ORDER BY abs(avg(e.level_id) - ?), h.number",
    [
      Integer(c.heat.dance_id),
      @db.opt_text(c.heat.category),
      Integer(c.entry.level_id),
    ],
  )
  let people = [c.lead, c.follow].filter(p => p.id != 0)
  for r in choices {
    let number = r[0].real().unwrap_or(0)
    let there = limited
      .iter()
      .all(p => {
        !people.any(q => q.id == p.id) ||
        (starts.get(number) is Some(at) && p.can(at))
      })
    if scored.contains(number) ||
      !there ||
      (size is Some(most) && r[1].int().unwrap_or(0) >= most) {
      continue
    }
    let others = self.db.query(
      "SELECT p.id, p.exclude_id FROM people p JOIN entries e ON p.id IN (e.lead_id, e.follow_id) JOIN heats h ON h.entry_id = e.id WHERE abs(h.number) = ? AND p.id <> 0",
      [Real(number)],
    )
    let clash = others.any(o => {
      people.any(p => {
        o[0].int() == Some(p.id) ||
        o[1].int() == Some(p.id) ||
        (p.exclude_id is Some(_) && p.exclude_id == o[0].int())
      })
    })
    if !clash {
      return Some(number)
    }
  }
  None
}

///|
/// Gives couples without a judge to the one with the fewest in their heat, if judges are assigned
/// couples and have been.
fn Site::judge_late(self : Site, event : @rows.Event) -> Unit raise {
  let ids = sql => self.db.query(sql, []).filter_map(r => r[0].int())
  if event.assign_judges == 0 ||
    self.db.count(
      "SELECT EXISTS (SELECT 1 FROM scores WHERE coalesce(value, good, bad, comments) IS NULL)",
      [],
    ) ==
    0 {
    return
  }
  let judges = ids(
    "SELECT id FROM people WHERE type = 'Judge' AND id NOT IN (SELECT person_id FROM judges WHERE NOT present) ORDER BY id",
  )
  if judges.is_empty() {
    return
  }
  let judges = (self.deal)(judges.length()).map(i => judges[i])
  let heats = ids(
    "SELECT id FROM heats WHERE number > 0 AND category IS NOT 'Solo' AND id NOT IN (SELECT heat_id FROM scores WHERE heat_id IS NOT NULL) ORDER BY number, id",
  )
  for heat in heats {
    let has = Map([])
    for
      r in self.db.query(
        "SELECT s.judge_id, count(*) FROM scores s JOIN heats h ON h.id = s.heat_id WHERE h.number = (SELECT number FROM heats WHERE id = ?) GROUP BY s.judge_id",
        [Integer(heat)],
      ) {
      if (r[0].int(), r[1].int()) is (Some(judge), Some(n)) {
        has[judge] = n
      }
    }
    let count = (judge : Int64) => has.get(judge).unwrap_or(0L)
    let mut best = judges[0]
    for judge in judges {
      if count(judge) <= count(best) {
        best = judge
      }
    }
    ignore(
      @rows.insert(
        self.db,
        (
          {
            id: 0,
            bad: None,
            comments: None,
            created_at: "",
            good: None,
            heat_id: Some(heat),
            judge_id: best,
            person_id: None,
            slot: None,
            updated_at: "",
            value: None,
          } : @rows.Score),
      ),
    )
  }
}
