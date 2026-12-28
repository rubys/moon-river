///|
/// The form for one heat: who, as for an entry, and then its number, dance and judge.
priv struct HeatForm {
  who : EntryForm
  heat : @rows.Heat
  /// Whether the number can be changed: only once the agenda is locked.
  locked : Bool
  /// Empty if there's only one ballroom.
  ballrooms : Array[(String, String)]
  dances : Array[(String, String)]
  /// The dance of the same name in each category of the agenda, if there's a choice.
  places : Array[(String, String)]
  /// The judge it's assigned to, if it isn't scored yet, and those there are.
  judge : Int64?
  judges : Array[(String, String)]
  /// Where to go when it's saved, if not to the person.
  next : String?
}

///|
/// `freestyle_category`: the first category a dance has for anything but solos.
fn Agenda::any_category(self : Agenda, dance : @rows.Dance) -> @rows.Category? {
  [
    dance.open_category_id,
    dance.closed_category_id,
    dance.multi_category_id,
    dance.pro_open_category_id,
    dance.pro_closed_category_id,
    dance.pro_multi_category_id,
  ]
  .iter()
  .filter_map(id => id.bind(id => self.categories.get(id)))
  .next()
}

///|
/// The categories a dance is in, by way of the dances of the same name, in the agenda's order.
fn dance_places(
  agenda : Agenda,
  dance : @rows.Dance,
) -> Array[(String, String)] {
  let places = agenda.dances
    .values()
    .filter(d => d.name == dance.name)
    .filter_map(d => agenda.any_category(d).map(c => (d, c)))
    .to_array()
  places.stable_sort_by((a, b) => {
    a.1.order.unwrap_or(0).compare(b.1.order.unwrap_or(0))
  })
  places.map(p => (p.0.id.to_string(), p.1.name))
}

///|
/// The judge a heat is assigned to, if there's one who hasn't scored it: the score, and whose it is.
fn Site::assigned(self : Site, heat : Int64) -> (Int64, Int64)? raise {
  let scores = self.db.query(
    "SELECT id, judge_id FROM scores WHERE heat_id = ? AND coalesce(value, good, bad) IS NULL",
    [Integer(heat)],
  )
  match scores {
    [score] =>
      match (score[0].int(), score[1].int()) {
        (Some(id), Some(judge)) => Some((id, judge))
        _ => None
      }
    _ => None
  }
}

///|
/// The form for `heat`, danced by `entry`: as they are, or as they were typed.
fn Site::heat_form(
  self : Site,
  heat : @rows.Heat,
  entry : @rows.Entry,
  primary : @rows.Person?,
  next : String?,
  errors~ : Array[@web.FieldError] = [],
  whose~ : @rows.Entry = entry,
) -> HeatForm raise {
  let who = self.form_of_entry(entry, primary, None, errors~, whose~)
  let event = who.event
  let who = {
    ..who,
    form: { model: "heat", errors, },
    // This form doesn't ask who's billed.
    studios: [],
    top_level: if entry.level_id == 0 {
      self.db.value("SELECT max(id) FROM levels", []).int()
    } else {
      who.top_level
    },
  }
  let dance : @rows.Dance = find(self.db, heat.dance_id)
  let dances = self.menu(
    "SELECT id, name FROM dances \{if event.agenda_based_entries { "WHERE \"order\" >= 0 " } else { "" }}ORDER BY name",
    [],
  )
  let agenda = agenda(self.db)
  let offered = dances.iter().any(d => d.0 == dance.id.to_string()) &&
    agenda.any_category(dance) is Some(_)
  let places = if event.agenda_based_entries && !offered {
    dance_places(agenda, dance)
  } else {
    []
  }
  let places = if places.length() > 1 &&
    !places.iter().any(p => p.0 == dance.id.to_string()) {
    // As it is for now, rather than the first that there is.
    let now = agenda.category({
      number: number_of_heat(heat),
      category: heat.category.unwrap_or(""),
      dance: dance.id,
      pro: is_professional(find(self.db, entry.lead_id)) &&
      is_professional(find(self.db, entry.follow_id)),
      own: None,
    })
    [(dance.id.to_string(), now.map(c => c.name).unwrap_or("None")), ..places]
  } else {
    places
  }
  let judge = if event.assign_judges == 0 {
    None
  } else {
    self.assigned(heat.id).map(s => s.1)
  }
  {
    who,
    heat,
    locked: event.locked,
    ballrooms: if event.ballrooms > 1 ||
      self.db.count("SELECT count(*) FROM categories WHERE ballrooms > 1", []) >
      0 {
      self.ballroom_options(event)
    } else {
      []
    },
    dances: with_dance(dances, dance),
    places: if places.length() > 1 {
      places
    } else {
      []
    },
    judge,
    judges: match judge {
      Some(id) =>
        // Those who are there, and the one it has now.
        self
        .menu(
          "SELECT id, name FROM people WHERE (type = 'Judge' AND id NOT IN (SELECT person_id FROM judges WHERE NOT present)) OR id = ? ORDER BY name",
          [Integer(id)],
        )
        .map(j => (j.0, display_name(j.1)))
      None => []
    },
    next: next.bind(own_page),
  }
}

///|
fn Site::heat_edit(
  self : Site,
  page : Page,
  id : Int64,
  primary : String?,
  next : String?,
) -> Page raise {
  let heat : @rows.Heat = find(self.db, id)
  let primary = match primary {
    Some(id) => Some(self.primary(id))
    None => None
  }
  let entry : @rows.Entry = find(self.db, heat.entry_id)
  page.showing(heat_edit(self, self.heat_form(heat, entry, primary, next)))
}

///|
/// Which dance of the same name is danced among the heats of a number, if those are routines.
fn Site::routine_at(
  self : Site,
  number : Double,
  category : String,
  dance : @rows.Dance,
  pro : Bool,
) -> Int64? raise {
  let agenda = agenda(self.db)
  let (there, _) = couples(self.db, "number = ?", [Real(number)])
  guard there.get(0) is Some(first) &&
    agenda.category(first.placed()) is Some(routines) &&
    routines.routines == Some(true) else {
    return None
  }
  let same = [
    dance,
    ..agenda.dances.values().filter(d => d.name == dance.name).to_array(),
  ]
  same
  .iter()
  .find_first(d => {
    agenda
    .category({ number, category, dance: d.id, pro, own: None, })
    .map(c => c.id) ==
    Some(routines.id)
  })
  .map(d => d.id)
}

///|
/// Saves one heat. Whoever dances it may have another entry then, and it keeps its place on the
/// agenda unless it's another dance.
fn Site::heat_update(
  self : Site,
  page : Page,
  id : Int64,
  params : @web.Params,
) -> Answer raise {
  let heat : @rows.Heat = find(self.db, id)
  let was : @rows.Entry = find(self.db, heat.entry_id)
  let form = params.expect("heat")
  let event = self.event()
  let judged = self.any_scores()
  let { person, lead, follow, entry, errors, } = self.chosen(
    form,
    event,
    age=was.age_id,
    all=true,
  )
  let category = match form.text("category") {
    None => heat.category
    category => category
  }
  let chosen = form.int("dance_id").unwrap_or(Some(heat.dance_id)).unwrap_or(-1)
  let moved = chosen != heat.dance_id || category != heat.category
  let dance : @rows.Dance? = @rows.by_id(self.db, chosen)
  let typed = form.text("number").map(n => cast_number(n).unwrap_or(0))
  let pro = is_professional(lead) && is_professional(follow)
  let dance = match dance {
    None => None
    Some(dance) => {
      let id = self.divided(dance, entry, lead, follow)
      let part : @rows.Dance = find(self.db, id)
      let id = match typed {
        Some(n) if event.agenda_based_entries && n != 0 =>
          self.routine_at(n, category.unwrap_or(""), part, pro).unwrap_or(id)
        _ => id
      }
      let part : @rows.Dance = find(self.db, id)
      Some(part)
    }
  }
  let changed = {
    ..heat,
    category,
    dance_id: dance.map(d => d.id).unwrap_or(heat.dance_id),
    number: if moved {
      Some(0)
    } else {
      match typed {
        Some(n) => Some(n)
        None => heat.number
      }
    },
    ballroom: match form.text("ballroom") {
      None => heat.ballroom
      Some("") => None
      room => room
    },
  }
  let over = if dance is Some(dance) && moved {
    self.too_many(event, heat, category.unwrap_or(""), dance, lead, follow)
  } else {
    None
  }
  let errors : Array[@web.FieldError] = match over {
    Some(error) => [error]
    None => {
      let wrong : Array[@web.FieldError] = []
      if dance is None {
        wrong.push({ field: "dance", message: "must exist", })
      }
      if !errors.is_empty() {
        wrong.push({ field: "entry", message: "is invalid", })
      }
      wrong
    }
  }
  let next = params.get("return-to")
  if !errors.is_empty() {
    // The limit is on the dance, so the number that was typed isn't lost.
    let shown = if over is Some(_) {
      { ..heat, category: changed.category, dance_id: changed.dance_id, }
    } else {
      changed
    }
    let again = self.heat_form(
      shown,
      entry,
      Some(person),
      next,
      errors~,
      whose=was,
    )
    return page.showing(heat_edit(self, again)).answer(self, status=422)
  }
  let told = self.db.transaction(() => {
    self.everyone(entry)
    let entry_id = if entry.id == 0 {
      // The same two people are billed as they were.
      let same = entry.lead_id == was.lead_id &&
        entry.follow_id == was.follow_id
      @rows.insert(self.db, {
        ..entry,
        studio_id: if same {
          was.studio_id
        } else {
          None
        },
      })
    } else {
      entry.id
    }
    ignore(@rows.update(self.db, heat, { ..changed, entry_id, }))
    let judge = params.get("judge_id").bind(@web.cast_int)
    let mut told = false
    if judge is Some(judge) && self.assigned(id) is Some((score, _)) {
      let score : @rows.Score = find(self.db, score)
      ignore(@rows.update(self.db, score, { ..score, judge_id: judge, }))
      told = score.comments is Some(_)
    }
    if entry_id != was.id &&
      self.db.count("SELECT count(*) FROM heats WHERE entry_id = ?", [
        Integer(was.id),
      ]) ==
      0 {
      ignore(destroy(self.db, "entries", [was.id]))
    }
    self.judge_late(event)
    told
  })
  {
    ..self.redirect(
      next.bind(own_page).unwrap_or(self.person_path(person.id)),
      notice="Heat was successfully updated.",
    ),
    broadcasts: self.heats_changed(
      event,
      { total: None, numbered: true, scored: told, },
      judged,
    ),
  }
}

///|
/// What's wrong if a heat can't be to another dance or of another kind, as one of the two would have
/// more of those than the limit.
fn Site::too_many(
  self : Site,
  event : @rows.Event,
  heat : @rows.Heat,
  category : String,
  dance : @rows.Dance,
  lead : @rows.Person,
  follow : @rows.Person,
) -> @web.FieldError? raise {
  let kind = category => {
    match category {
      "Open" | "Closed" if event.heat_range_cat == Some(1) => "Open/Closed"
      _ => category
    }
  }
  if dance.id == heat.dance_id &&
    kind(category) == kind(heat.category.unwrap_or("")) {
    return None
  }
  let any = self.db.count(
      "SELECT count(*) FROM dances WHERE \"limit\" IS NOT NULL",
      [],
    ) >
    0
  for person in [lead, follow] {
    if is_student(person) || any {
      let over = self.over_limit(event, person.id, dance, category, 1, -1)
      if over is Some((limit, of)) {
        let limit = if dance.semi_finals {
          "1 (scrutineering)"
        } else {
          limit.to_string()
        }
        return Some({
          field: "dance_id",
          message: "limit of \{limit} reached for \{of}.",
        })
      }
    }
  }
  None
}
