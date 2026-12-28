///|
/// What the form says of who's in an entry.
priv struct Chosen {
  /// Whose entry it was entered as.
  person : @rows.Person
  lead : @rows.Person
  follow : @rows.Person
  /// The entry these people have already, or a new one, with id 0.
  entry : @rows.Entry
  /// What's wrong with it, if anything.
  errors : Array[@web.FieldError]
}

///|
/// `Entry#has_one_instructor`: a student dances with an instructor, or has one; and it's only one.
fn Site::instructor_errors(
  self : Site,
  event : @rows.Event,
  lead : @rows.Person,
  follow : @rows.Person,
  instructor : Int64?,
) -> Array[@web.FieldError] raise {
  if lead.id == 0 && follow.id == 0 {
    return []
  }
  let alone = event.partnerless_entries && (lead.id == 0 || follow.id == 0)
  let n = [
      is_professional(lead),
      is_professional(follow),
      instructor is Some(_),
    ]
    .filter(x => x)
    .length()
  let wrong = (field, message) => [({ field, message, } : @web.FieldError)]
  if n == 0 {
    return wrong(
      "instructor_id",
      if alone {
        "Partnerless entries must have an instructor"
      } else {
        "All entries must have an instructor"
      },
    )
  }
  if n > 1 {
    return if instructor is Some(_) {
      wrong("instructor_id", "Entry already has an instructor")
    } else if !event.pro_heats {
      wrong("lead_id", "All entries must include a student")
    } else {
      []
    }
  }
  if instructor is Some(id) {
    let instructor : @rows.Person? = @rows.by_id(self.db, id)
    if !(instructor is Some(p) && is_professional(p)) {
      return wrong("instructor_id", "Instructor must be a profressional")
    }
  }
  []
}

///|
/// `find_or_create_entry`: the entry for the people, age and level in the form. `age`: what it was, for
/// an event that doesn't keep ages. `teacher`: a formation's instructor, who's first in its list.
/// `all`: it can be at all levels or ages, 0, even if there's no such level or age yet.
fn Site::chosen(
  self : Site,
  form : @web.Fields,
  event : @rows.Event,
  age? : Int64,
  teacher? : Int64,
  all~ : Bool = false,
) -> Chosen raise {
  let who = field => {
    match form.text(field).unwrap_or("0") {
      "0" if all => self.nobody()
      id => self.primary(id)
    }
  }
  let person = who("primary")
  let partner = who("partner")
  let (lead, follow) = if person.role == Some("Follower") ||
    partner.role == Some("Leader") ||
    form.text("role") == Some("Follower") {
    (partner, person)
  } else {
    (person, partner)
  }
  let instructor_id = if is_professional(lead) || is_professional(follow) {
    None
  } else {
    let field = if form.text("instructor_id") is Some(_) {
      "instructor_id"
    } else {
      "instructor"
    }
    form.int(field).unwrap_or(teacher)
  }
  let there = (table, field) => {
    let id = form.int(field).unwrap_or(None)
    if all && id == Some(0) {
      return id
    }
    self.db
    .value("SELECT id FROM \{table} WHERE id = ?", [@db.opt_int(id)])
    .int()
  }
  let level = there("levels", "level")
  // An event that doesn't keep ages has everyone in the first.
  let age = if form.text("age") is None && age is Some(_) {
    age
  } else if form.text("age") is None {
    self.db.value("SELECT id FROM ages ORDER BY id LIMIT 1", []).int()
  } else {
    there("ages", "age")
  }
  let found : @rows.Entry? = @rows.first(
    self.db,
    "WHERE lead_id = ? AND follow_id = ? AND age_id = ? AND level_id = ? AND instructor_id IS ?",
    [
      Integer(lead.id),
      Integer(follow.id),
      @db.opt_int(age),
      @db.opt_int(level),
      @db.opt_int(instructor_id),
    ],
  )
  let errors = self.instructor_errors(event, lead, follow, instructor_id)
  if age is None {
    errors.push({ field: "age", message: "must exist", })
  }
  if level is None {
    errors.push({ field: "level", message: "must exist", })
  }
  let entry = match found {
    Some(entry) => entry
    None => {
      let blank : @rows.Entry = @rows.Row::blank()
      {
        ..blank,
        lead_id: lead.id,
        follow_id: follow.id,
        instructor_id,
        age_id: age.unwrap_or(0),
        level_id: level.unwrap_or(0),
      }
    }
  }
  { person, lead, follow, entry, errors, }
}

///|
/// Who has limits: students, as professionals dance with many of them. A dance's own limit is for
/// everyone. `kind`: a person's type. `any`: whether any dance has one.
fn limited(kind : String?, any : Bool) -> Bool {
  kind == Some("Student") || any
}

///|
/// How many heats of a dance someone would have too many of, if this many were added to an entry:
/// the limit, and what it's a limit on.
fn Site::over_limit(
  self : Site,
  event : @rows.Event,
  person : Int64,
  dance : @rows.Dance,
  category : String,
  more : Int32,
  entry : Int64,
) -> (Int64, String)? raise {
  let limit = if dance.semi_finals {
    Some(1L)
  } else {
    match dance.limit {
      Some(n) => Some(n)
      None => event.dance_limit
    }
  }
  guard limit is Some(limit) else { return None }
  let together = event.heat_range_cat == Some(1)
  let (within, called) = match category {
    "Open" | "Closed" if together => ("'Open', 'Closed'", "Open/Closed")
    "Open" | "Closed" => ("'\{category}'", category)
    // Only those two are counted for the rest of someone's entries.
    _ => ("''", category)
  }
  let count = role => {
    self.db.count(
      "SELECT count(*) FROM heats h JOIN entries e ON e.id = h.entry_id WHERE e.\{role} = ? AND h.dance_id = ? AND e.id <> ? AND h.number >= 0 AND h.category IN (\{within})",
      [Integer(person), Integer(dance.id), Integer(entry)],
    )
  }
  let (leads, follows) = (count("lead_id"), count("follow_id"))
  // Someone who leads and follows is on the floor for all of them.
  if leads + follows + more.to_int64() > limit {
    Some((limit, called))
  } else {
    None
  }
}

///|
/// Whether a part of a split competition is for a couple.
fn divided_for(
  part : @rows.MultiLevel,
  entry : @rows.Entry,
  lead : @rows.Person,
  follow : @rows.Person,
) -> Bool {
  let within = (n, from : Int64?, to : Int64?) => {
    match (from, to) {
      (Some(from), Some(to)) => n >= from && n <= to
      _ => true
    }
  }
  let kind = couple_type(lead, follow)
  within(entry.level_id, part.start_level, part.stop_level) &&
  within(entry.age_id, part.start_age, part.stop_age) &&
  (match part.couple_type {
    None | Some("") => true
    Some("Pro-Am") => kind is ("Amateur Lead" | "Amateur Follow")
    Some("Amateur Couple" | "Amateur Lead" | "Amateur Follow" as only) =>
      kind == only
    Some(_) => true
  })
}

///|
/// The dance a new heat is for: of a competition that's split, the couple's part.
fn Site::divided(
  self : Site,
  dance : @rows.Dance,
  entry : @rows.Entry,
  lead : @rows.Person,
  follow : @rows.Person,
) -> Int64 raise {
  if self.db.count("SELECT count(*) FROM multis WHERE parent_id = ?", [
      Integer(dance.id),
    ]) ==
    0 {
    return dance.id
  }
  let parts : Array[@rows.MultiLevel] = @rows.select(
    self.db,
    "WHERE dance_id IN (SELECT id FROM dances WHERE name = ?) ORDER BY start_level",
    [Text(dance.name)],
  )
  match parts.iter().find_first(p => divided_for(p, entry, lead, follow)) {
    Some(part) => part.dance_id
    None => dance.id
  }
}

///|
/// The form's number for each dance that it has.
fn wanted(
  form : @web.Fields,
  dances : Array[@rows.Dance],
) -> Map[(String, Int64), Int32] {
  let entries = form.under("entries")
  let there = entries.keys()
  let wanted = Map([])
  for category in entry_categories {
    if there.contains(category) {
      let typed = entries.under(category)
      for dance in dances {
        guard typed.text(dance.id.to_string()) is Some(n) else { continue }
        let n = @web.cast_int(n).unwrap_or(0)
        // Nobody dances this many: a slip shouldn't fill the event.
        wanted[(category, dance.id)] = if n < 0 {
          0
        } else if n > 100 {
          100
        } else {
          n.to_int()
        }
      }
    }
  }
  wanted
}

///|
/// What came of changing an entry's heats.
priv struct Changed {
  /// How many were added or taken away. None: the form had none.
  total : Int32?
  /// Whether some had numbers, which the counter goes by.
  numbered : Bool
  /// Whether a score went with one.
  scored : Bool
}

///|
/// Makes an entry have as many heats of each dance as the form says. Those with a number are
/// scratched rather than removed, and put back before any are added. `fresh`: these are more, for an
/// entry that may have some.
fn Site::change_heats(
  self : Site,
  event : @rows.Event,
  entry : @rows.Entry,
  lead : @rows.Person,
  follow : @rows.Person,
  wanted : Map[(String, Int64), Int32],
  dances : Array[@rows.Dance],
  fresh~ : Bool,
) -> Changed raise {
  if wanted.is_empty() {
    return { total: None, numbered: false, scored: false, }
  }
  let heats = self.heats_in(entry.id)
  let sent = (category, id) => wanted.contains((category, id))
  let mut total = 0
  let mut numbered = false
  let mut scored = false
  for category in entry_categories {
    for dance in dances {
      guard wanted.get((category, dance.id)) is Some(want) else { continue }
      let these = heats.filter(h => {
        box_of(event, h, dances, sent) == (category, dance.id)
      })
      let was = if fresh {
        0
      } else {
        these.filter(h => number_of_heat(h) >= 0).length()
      }
      let turn = (heat : @rows.Heat) => {
        ignore(
          @rows.update(self.db, heat, {
            ..heat,
            number: Some(-number_of_heat(heat)),
          }),
        )
        numbered = true
      }
      total += if want > was { want - was } else { was - want }
      for i = want; i < was; i = i + 1 {
        let heat = these[i]
        if number_of_heat(heat) == 0 {
          if destroy(self.db, "heats", [heat.id]) {
            scored = true
          }
        } else if number_of_heat(heat) > 0 {
          turn(heat)
        }
      }
      let scratched = these.filter(h => number_of_heat(h) < 0)
      for i = 0; i < want - was; i = i + 1 {
        if scratched.get(i) is Some(heat) {
          turn(heat)
          continue
        }
        let blank : @rows.Heat = @rows.Row::blank()
        let id = @rows.insert(self.db, {
          ..blank,
          number: Some(0),
          entry_id: entry.id,
          category: Some(category),
          dance_id: self.divided(dance, entry, lead, follow),
        })
        // The counter also looks when a heat's added.
        numbered = true
        if category == "Solo" {
          let last = self.db
            .value("SELECT max(\"order\") FROM solos", [])
            .int()
            .unwrap_or(0)
          let solo : @rows.Solo = @rows.Row::blank()
          ignore(
            @rows.insert(self.db, {
              ..solo,
              heat_id: id,
              order: Some(last + 1),
            }),
          )
        }
      }
    }
  }
  { total: Some(total), numbered, scored, }
}

///|
/// The dances someone would have too many heats of.
fn Site::limit_errors(
  self : Site,
  event : @rows.Event,
  entry : Int64,
  lead : @rows.Person,
  follow : @rows.Person,
  wanted : Map[(String, Int64), Int32],
  dances : Array[@rows.Dance],
  fresh~ : Bool,
) -> Array[@web.FieldError] raise {
  let any = dances.iter().any(d => d.limit is Some(_))
  if event.dance_limit is None && !any {
    return []
  }
  let there = count_heats(event, self.heats_in(entry), dances, (category, id) => {
    wanted.contains((category, id))
  })
  // What the entry will have.
  let all = (category, id) => {
    let now = there.get((category, id)).unwrap_or(0)
    match wanted.get((category, id)) {
      Some(want) => if fresh { now + want } else { want }
      None => now
    }
  }
  let errors = []
  for category in entry_categories {
    for dance in dances {
      guard wanted.get((category, dance.id)) is Some(want) else { continue }
      let now = if fresh {
        0
      } else {
        there.get((category, dance.id)).unwrap_or(0)
      }
      if want <= now {
        continue
      }
      let more = match category {
        "Open" | "Closed" if event.heat_range_cat == Some(1) =>
          all("Open", dance.id) + all("Closed", dance.id)
        _ => all(category, dance.id)
      }
      for person in [lead, follow] {
        if limited(person.type_, any) {
          let over = self.over_limit(
            event,
            person.id,
            dance,
            category,
            more,
            entry,
          )
          if over is Some((limit, of)) {
            let limit = if dance.semi_finals {
              "1 (scrutineering)"
            } else {
              limit.to_string()
            }
            errors.push(
              (
                {
                  field: "base",
                  message: "\{dance.name} \{of} heats are limited to \{limit}.",
                } : @web.FieldError),
            )
            break
          }
        }
      }
    }
  }
  errors
}

///|
/// "1 heat", "2 heats".
fn heats_text(n : Int32) -> String {
  "\{n} \{if n == 1 { "heat" } else { "heats" }}"
}

///|
/// Whether judging has started.
fn Site::any_scores(self : Site) -> Bool raise {
  self.db.count("SELECT EXISTS (SELECT 1 FROM scores)", []) > 0
}

///|
/// What open pages are told once heats have changed.
fn Site::heats_changed(
  self : Site,
  event : @rows.Event,
  done : Changed,
  judged : Bool,
) -> Array[Broadcast] raise {
  let told = []
  // The counter goes by which heats there are, once judging has started.
  if done.numbered && event.locked && judged {
    told.push(self.counter_update(event))
  }
  if done.scored {
    told.push(self.score_update())
  }
  told
}

///|
fn Site::entry_create(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Answer raise {
  let form = params.expect("entry")
  let event = self.event()
  let judged = self.any_scores()
  let chosen = self.chosen(form, event)
  let { person, lead, follow, entry, errors, } = chosen
  let dances : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY id", [])
  let wanted = wanted(form, dances)
  let over = self.limit_errors(
    event,
    entry.id,
    lead,
    follow,
    wanted,
    dances,
    fresh=true,
  )
  if !errors.is_empty() || !over.is_empty() {
    // As in showcase, too many heats are said first and leave what was entered. Other mistakes start again.
    let (wrong, counts) = if over.is_empty() {
      (errors, Map([]))
    } else {
      (over, wanted)
    }
    let again = if entry.id != 0 && !over.is_empty() {
      // A couple who have an entry already are shown that one, as it would be.
      let heats = self.heats_in(entry.id)
      let counts = count_heats(event, heats, dances, (category, id) => {
        wanted.contains((category, id))
      })
      for box, n in wanted {
        counts[box] = counts.get(box).unwrap_or(0) + n
      }
      let person = self.entered_as(entry, Some(person))
      self.entry_form(
        person,
        Some((entry, heats)),
        person.studio_id,
        over,
        counts~,
        next?=params.get("next"),
      )
    } else {
      self.entry_form(person, None, person.studio_id, wrong, counts~)
    }
    return page.showing(entry_edit(self, again)).answer(self, status=422)
  }
  let done = self.db.transaction(() => {
    let entry = if entry.id == 0 {
      { ..entry, id: @rows.insert(self.db, entry), }
    } else {
      entry
    }
    let done = self.change_heats(
      event,
      entry,
      lead,
      follow,
      wanted,
      dances,
      fresh=true,
    )
    if event.package_required {
      for dancer in [lead, follow] {
        ignore(@rows.update(self.db, dancer, self.with_package(dancer)))
      }
    }
    done
  })
  {
    ..self.redirect(
      self.person_path(person.id),
      notice="\{heats_text(done.total.unwrap_or(0))} successfully created.",
    ),
    broadcasts: self.heats_changed(event, done, judged),
  }
}

///|
/// Changes an entry. If who's in it is changed, or their level, its heats go to the entry for that,
/// and this one is removed.
fn Site::entry_update(
  self : Site,
  page : Page,
  id : Int64,
  params : @web.Params,
) -> Answer raise {
  let was : @rows.Entry = find(self.db, id)
  let form = params.expect("entry")
  let event = self.event()
  let judged = self.any_scores()
  let chosen = self.chosen(form, event, age=was.age_id)
  let { person, entry, errors, .. } = chosen
  let dances : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY id", [])
  let wanted = wanted(form, dances)
  let lead : @rows.Person = find(self.db, was.lead_id)
  let follow : @rows.Person = find(self.db, was.follow_id)
  let over = self.limit_errors(
    event,
    id,
    lead,
    follow,
    wanted,
    dances,
    fresh=false,
  )
  if !errors.is_empty() || !over.is_empty() {
    let person = self.entered_as(was, Some(person))
    // What was typed, and what there is of anything that wasn't sent.
    let heats = self.heats_in(id)
    let counts = count_heats(event, heats, dances, (category, id) => {
      wanted.contains((category, id))
    })
    for box, n in wanted {
      counts[box] = n
    }
    let again = self.entry_form(
      person,
      Some((was, heats)),
      self.entry_studio(was),
      if over.is_empty() {
        errors
      } else {
        over
      },
      counts~,
      next?=params.get("next"),
    )
    return page.showing(entry_edit(self, again)).answer(self, status=422)
  }
  let before = self.heats_in(id).length()
  let (done, notice) = self.db.transaction(() => {
    let mut done = self.change_heats(
      event,
      was,
      lead,
      follow,
      wanted,
      dances,
      fresh=false,
    )
    let mut at = was
    if entry.id != id {
      at = if entry.id == 0 {
        { ..entry, id: @rows.insert(self.db, entry), }
      } else {
        entry
      }
      let moved = self.move_heats(was, at)
      done = {
        total: Some(moved),
        numbered: done.numbered || moved > 0,
        scored: destroy(self.db, "entries", [id]) || done.scored,
      }
    }
    if form.int("studio_id") is Some(studio_id) {
      // The studio it would be billed to anyway isn't a choice of one.
      let teacher : @rows.Person? = match at.instructor_id {
        Some(id) => @rows.by_id(self.db, id)
        None => None
      }
      let usual = invoice_studio(at, chosen.lead, chosen.follow, teacher, event)
      if at.studio_id is Some(_) || studio_id != usual {
        ignore(@rows.update(self.db, at, { ..at, studio_id, }))
      }
    }
    let more = self.heats_in(at.id).length() - before
    let notice = match done.total {
      Some(n) if n == more => "\{heats_text(n)} added."
      Some(n) if -n == more => "\{heats_text(n)} removed."
      n => "\{heats_text(n.unwrap_or(0))} changed."
    }
    (done, notice)
  })
  {
    ..self.redirect(
      form.text("next").bind(own_page).unwrap_or(self.person_path(person.id)),
      notice~,
    ),
    broadcasts: self.heats_changed(event, done, judged),
  }
}

///|
/// Gives an entry's heats to another. Those at a time when a new partner is dancing already lose
/// their number.
fn Site::move_heats(
  self : Site,
  from : @rows.Entry,
  to : @rows.Entry,
) -> Int32 raise {
  let busy : Map[Int64, Unit] = Map([])
  for dancer in [to.lead_id, to.follow_id] {
    // Nobody can be in as many heats at once as needed.
    if dancer == 0 || dancer == from.lead_id || dancer == from.follow_id {
      continue
    }
    for
      r in self.db.query(
        "SELECT number FROM heats WHERE number >= 1 AND entry_id IN (SELECT id FROM entries WHERE lead_id = ?1 OR follow_id = ?1)",
        [Integer(dancer)],
      ) {
      if r[0].real() is Some(n) {
        busy[n.to_int64()] = ()
      }
    }
  }
  let heats = self.heats_in(from.id)
  for heat in heats {
    let n = number_of_heat(heat)
    let clash = n > 0 && is_whole(n) && busy.contains(n.to_int64())
    ignore(
      @rows.update(self.db, heat, {
        ..heat,
        entry_id: to.id,
        number: if clash {
          Some(0)
        } else {
          heat.number
        },
      }),
    )
  }
  heats.length()
}

///|
/// Removes an entry. One that's been given numbers is scratched instead, and then put back.
fn Site::entry_destroy(
  self : Site,
  id : Int64,
  primary : String?,
) -> Answer raise {
  let entry : @rows.Entry = find(self.db, id)
  let person = self.primary(primary.unwrap_or(""))
  let event = self.event()
  let judged = self.any_scores()
  let heats = self.heats_in(entry.id)
  let turn = (which : (Double) -> Bool, what : String) => {
    let these = heats.filter(h => which(number_of_heat(h)))
    self.db.transaction(() => {
      for heat in these {
        ignore(
          @rows.update(self.db, heat, {
            ..heat,
            number: Some(-number_of_heat(heat)),
          }),
        )
      }
    })
    (
      ({ total: None, numbered: true, scored: false, } : Changed),
      "\{heats_text(these.length())} \{what}.",
    )
  }
  let (done, notice) = match heats_now(heats) {
    Scratched => turn(n => n < 0, "restored")
    Scheduled => turn(n => n > 0, "scratched")
    Unscheduled =>
      (
        {
          total: None,
          numbered: false,
          scored: self.db.transaction(() => destroy(self.db, "entries", [id])),
        },
        "\{heats_text(heats.length())} successfully removed.",
      )
  }
  {
    ..self.redirect(self.person_path(person.id), status=303, notice~),
    broadcasts: self.heats_changed(event, done, judged),
  }
}
