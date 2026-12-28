///|
/// Shares out the couples to be judged, once more if need be: `assign_judges`. What's been judged already
/// is left alone.
fn Site::assign_judges(self : Site, id : Int64) -> Answer raise {
  let event = self.event()
  let assigned = self.db.transaction(() => {
    let judges = self.judges_present()
    if judges.is_empty() {
      return false
    }
    let agenda = agenda(self.db)
    let (all, _) = couples(self.db, "number >= 0 AND category IS NOT 'Solo'", [])
    in_order(all)
    self.clear_assignments(agenda, all)
    if event.student_judge_assignments {
      self.assign_categories(agenda, all, judges)
    }
    let begun = Map::from_iter(
      numbers(
        self.db,
        "SELECT DISTINCT h.number FROM scores s JOIN heats h ON h.id = s.heat_id WHERE h.number IS NOT NULL",
        [],
      )
      .iter()
      .map(n => (n, ())),
    )
    self.share_out(
      event,
      agenda,
      judges,
      all.filter(c => !begun.contains(c.number())),
    )
    true
  })
  self.redirect(
    self.person_path(id),
    notice=if assigned {
      "Judge assignments created"
    } else {
      "No judges are marked as present."
    },
  )
}

///|
fn Site::reset_assignments(self : Site, id : Int64) -> Answer raise {
  self.db.transaction(() => {
    let (all, _) = couples(self.db, "number >= 0 AND category IS NOT 'Solo'", [])
    in_order(all)
    self.clear_assignments(agenda(self.db), all)
  })
  self.redirect(self.person_path(id), notice="Assignments cleared")
}

///|
/// Gives couples without a judge one, if judges are assigned couples and have been.
fn Site::judge_late(self : Site, event : @rows.Event) -> Unit raise {
  if event.assign_judges == 0 ||
    self.db.count(
      "SELECT EXISTS (SELECT 1 FROM scores WHERE coalesce(value, good, bad, comments) IS NULL)",
      [],
    ) ==
    0 {
    return
  }
  let judges = self.judges_present()
  if judges.is_empty() {
    return
  }
  let (late, _) = couples(
    self.db,
    "number > 0 AND category IS NOT 'Solo' AND id NOT IN (SELECT heat_id FROM scores WHERE heat_id IS NOT NULL)",
    [],
  )
  in_order(late)
  self.share_out(event, agenda(self.db), judges, late)
}

///|
/// By number, and then as they were entered.
fn in_order(all : Array[Couple]) -> Unit {
  all.stable_sort_by((a, b) => {
    match a.number().compare(b.number()) {
      0 => a.heat.id.compare(b.heat.id)
      o => o
    }
  })
}

///|
/// Someone who can judge now, and the one ballroom they're to be in, if there is one.
priv struct Present {
  person : @rows.Person
  ballroom : String?
}

///|
/// The judges who are there, shuffled.
fn Site::judges_present(self : Site) -> Array[Present] raise {
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE type = 'Judge' ORDER BY id",
    [],
  )
  let judges = []
  for person in people {
    let settings = judge_settings(self.db, person.id)
    if settings.id == 0 || settings.present {
      let ballroom = if settings.id == 0 ||
        settings.ballroom == "Both" ||
        @web.is_blank(settings.ballroom) {
        None
      } else {
        Some(settings.ballroom)
      }
      judges.push({ person, ballroom, })
    }
  }
  (self.deal)(judges.length()).map(i => judges[i])
}

///|
/// The category whose students are judged once for all of it and not in each heat, if the heat's is.
fn Agenda::judged_whole(
  self : Agenda,
  event : @rows.Event,
  c : Couple,
) -> Int64? {
  if event.student_judge_assignments &&
    self.category(c.placed()) is Some({ use_category_scoring: true, id, .. }) {
    Some(id)
  } else {
    None
  }
}

///|
/// Each couple goes to a judge in their ballroom who isn't dancing, whoever has the fewest in the heat and
/// then in all. If nobody in their ballroom is free it's another, and if nobody is, they have none, and
/// the judges' lists show the heat in red.
fn Site::share_out(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  judges : Array[Present],
  these : Array[Couple],
) -> Unit raise {
  let these = these.filter(c => agenda.judged_whole(event, c) is None)
  let heats : Map[Double, Array[Couple]] = Map([])
  for c in these {
    heats.get_or_init(c.number(), () => []).push(c)
  }
  // Which ballroom matters only if it does to a judge.
  let rooms : Map[Int64, String] = Map([])
  if judges.any(j => j.ballroom is Some(_)) {
    let wanted = Map::from_iter(
      heats.keys().filter(n => n > 0).map(n => (n, ())),
    )
    for _, floors in self.placed_in(event, agenda, wanted) {
      for floor in floors {
        if floor.0 is Some(room) {
          for c in floor.1 {
            rooms[c.heat.id] = room
          }
        }
      }
    }
  }
  let dancing : Map[Double, Map[Int64, Unit]] = Map([])
  if judges.any(j => j.person.exclude_id is Some(_)) {
    for
      r in self.db.query(
        "SELECT coalesce(h.number, 0), e.lead_id, e.follow_id FROM heats h JOIN entries e ON e.id = h.entry_id",
        [],
      ) {
      if r[0].real() is Some(n) {
        let who = dancing.get_or_init(n, () => Map([]))
        for id in [r[1].int(), r[2].int()].iter().filter_map(id => id) {
          who[id] = ()
        }
      }
    }
  }
  let given : Map[(Double, Int64), Int64] = Map([])
  for
    r in self.db.query(
      "SELECT coalesce(h.number, 0), s.judge_id, count(*) FROM scores s JOIN heats h ON h.id = s.heat_id GROUP BY 1, 2",
      [],
    ) {
    if (r[0].real(), r[1].int(), r[2].int())
      is (Some(n), Some(judge), Some(count)) {
      given[(n, judge)] = count
    }
  }
  let total : Map[Int64, Int64] = Map([])
  for number, couples in heats {
    let free = judges.filter(j => {
      !(j.person.exclude_id is Some(own) &&
        dancing.get(number).map(who => who.contains(own)).unwrap_or(false))
    })
    for c in couples {
      let near = match rooms.get(c.heat.id) {
        Some(room) => {
          free.filter(j => j.ballroom is None || j.ballroom == Some(room))
        }
        None => free
      }
      let able = if near.is_empty() { free } else { near }
      let load = (j : Present) => {
        (
          given.get((number, j.person.id)).unwrap_or(0),
          total.get(j.person.id).unwrap_or(0),
        )
      }
      guard able is [first, .. rest] else { continue }
      let mut best = first
      for j in rest {
        if load(j) < load(best) {
          best = j
        }
      }
      let judge = best.person.id
      given[(number, judge)] = load(best).0 + 1
      total[judge] = load(best).1 + 1
      self.assign(judge, c.heat.id, None)
    }
  }
}

///|
/// A judge who's to look at a couple, or at a student in a whole category, has a score that says nothing.
fn Site::assign(
  self : Site,
  judge : Int64,
  heat : Int64,
  student : Int64?,
) -> Unit raise {
  let new : @rows.Score = @rows.Row::blank()
  ignore(
    @rows.insert(self.db, {
      ..new,
      heat_id: Some(heat),
      judge_id: judge,
      person_id: student,
    }),
  )
}

///|
/// Takes back what nobody has acted on: not in heats where anyone has a mark or a comment, nor, in a
/// category that's judged as a whole, for students who have one and those they dance with.
fn Site::clear_assignments(
  self : Site,
  agenda : Agenda,
  all : Array[Couple],
) -> Unit raise {
  let scores : Array[@rows.Score] = @rows.select(self.db, "ORDER BY id", [])
  let heats : Map[Int64, Double] = Map([])
  for
    r in self.db.query("SELECT id, coalesce(number, 0) FROM heats", []) {
    if (r[0].int(), r[1].real()) is (Some(id), Some(number)) {
      heats[id] = number
    }
  }
  let number = (s : @rows.Score) => s.heat_id.bind(id => heats.get(id))
  let marked = (s : @rows.Score) => {
    s.value is Some(_) ||
    s.good is Some(_) ||
    s.bad is Some(_) ||
    !@web.is_blank(s.comments.unwrap_or(""))
  }
  let begun : Map[Double, Unit] = Map([])
  // By category, everyone who dances with someone marked.
  let judged : Map[Int64, Map[Int64, Unit]] = Map([])
  for s in scores {
    if !marked(s) {
      continue
    }
    if number(s) is Some(n) {
      begun[n] = ()
    }
    if s.heat_id is Some(id) && id < 0 && s.person_id is Some(student) {
      judged.get_or_init(-id, () => Map([]))[student] = ()
    }
  }
  for category, students in judged {
    for group in agenda.groups(all, category) {
      if group.students.any(id => students.contains(id)) {
        for id in group.students {
          students[id] = ()
        }
      }
    }
  }
  for s in scores {
    if marked(s) {
      continue
    }
    let stays = match s.heat_id {
      Some(id) if id < 0 =>
        s.person_id is Some(student) &&
        judged.get(-id).map(who => who.contains(student)).unwrap_or(false)
      _ => number(s).map(n => begun.contains(n)).unwrap_or(true)
    }
    if !stays {
      self.db.exec("DELETE FROM scores WHERE id = ?", [Integer(s.id)])
    }
  }
}

///|
/// Students who dance with each other in a category, and how often, all told.
priv struct Circle {
  students : Array[Int64]
  heats : Int32
}

///|
/// The students in a category, by who dances with whom.
fn Agenda::groups(
  self : Agenda,
  all : Array[Couple],
  category : Int64,
) -> Array[Circle] {
  let partners : Map[Int64, Array[Int64]] = Map([])
  let heats : Map[Int64, Int32] = Map([])
  for c in all {
    guard self.category(c.placed()) is Some({ id, .. }) && id == category else {
      continue
    }
    let students = [c.lead, c.follow].filter(is_student).map(p => p.id)
    for id in students {
      heats[id] = heats.get(id).unwrap_or(0) + 1
    }
    if students is [lead, follow] {
      partners.get_or_init(lead, () => []).push(follow)
      partners.get_or_init(follow, () => []).push(lead)
    }
  }
  let seen : Map[Int64, Unit] = Map([])
  let groups = []
  // Those who dance with another student come first.
  for start in [..partners.keys(), ..heats.keys()] {
    if seen.contains(start) {
      continue
    }
    seen[start] = ()
    let students = [start]
    let mut at = 0
    while at < students.length() {
      for other in partners.get(students[at]).unwrap_or([]) {
        if !seen.contains(other) {
          seen[other] = ()
          students.push(other)
        }
      }
      at += 1
    }
    groups.push({
      students,
      heats: students
      .iter()
      .fold(init=0, (sum, id) => sum + heats.get(id).unwrap_or(0)),
    })
  }
  groups
}

///|
/// Students who dance with each other have the same judge, and in each category another as far as possible.
fn Site::assign_categories(
  self : Site,
  agenda : Agenda,
  all : Array[Couple],
  judges : Array[Present],
) -> Unit raise {
  let categories : Array[@rows.Category] = @rows.select(
    self.db,
    "WHERE use_category_scoring ORDER BY \"order\", id",
    [],
  )
  // Who has judged whom.
  let before : Map[(Int64, Int64), Unit] = Map([])
  for category in categories {
    let loads : Map[Int64, Int32] = Map([])
    let kept : Map[Int64, Int64] = Map([])
    for
      r in self.db.query(
        "SELECT person_id, judge_id FROM scores WHERE heat_id = ? ORDER BY id",
        [Integer(-category.id)],
      ) {
      if (r[0].int(), r[1].int()) is (Some(student), Some(judge)) {
        kept[student] = judge
      }
    }
    let groups = agenda.groups(all, category.id)
    groups.stable_sort_by((a, b) => b.heats.compare(a.heats))
    let begun = (g : Circle) => g.students.any(id => kept.contains(id))
    for group in [..groups.filter(begun), ..groups.filter(g => !begun(g))] {
      let judge = if begun(group) {
        judges
        .iter()
        .find_first(j => {
          group.students.any(id => kept.get(id) == Some(j.person.id))
        })
        .map(j => j.person.id)
      } else {
        let load = (j : Present) => {
          let again = group.students
            .filter(id => before.contains((id, j.person.id)))
            .length()
          loads.get(j.person.id).unwrap_or(0) + 1000 * again
        }
        let mut best = judges[0]
        for j in judges {
          if load(j) < load(best) {
            best = j
          }
        }
        Some(best.person.id)
      }
      guard judge is Some(judge) else { continue }
      loads[judge] = loads.get(judge).unwrap_or(0) + group.heats
      for id in group.students {
        before[(id, judge)] = ()
        if !kept.contains(id) {
          self.assign(judge, -category.id, Some(id))
        }
      }
    }
  }
}
