///|
/// `Person`'s names are kept as "Last, First": one space between words, and one after a comma.
fn tidy_name(name : String) -> String {
  let words = @web.strip(name)
    .split(",")
    .map(part => {
      part
      .split(" ")
      .flat_map(w => {
        w.split("\t").flat_map(w => w.split("\n")).flat_map(w => w.split("\r"))
      })
      .filter(w => w != "")
      .to_array()
      .join(" ")
    })
    .to_array()
  words.join(", ")
}

///|
/// What the form says of a person, over what's there. As in showcase, what it doesn't have is
/// cleared, but for what their type doesn't have.
fn Site::change_person(
  self : Site,
  was : @rows.Person,
  form : @web.Fields,
  event : @rows.Event,
) -> @rows.Person raise {
  let number = name => form.int(name).unwrap_or(None)
  let type_ = form.text("type")
  let level : @rows.Level? = match form.text("level_id") {
    Some(id) => Some(find(self.db, @web.cast_int(id).unwrap_or(-1)))
    None => None
  }
  let person = {
    ..was,
    name: form.text("name").map(tidy_name).unwrap_or(""),
    studio_id: number("studio_id"),
    type_,
    exclude_id: number("exclude_id"),
    package_id: number("package_id"),
    invoice_to_id: number("invoice_to_id"),
    table_id: number("table_id"),
  }
  let person = if type_ == Some("Student") {
    { ..person, level_id: level.map(l => l.id), age_id: number("age_id"), }
  } else {
    person
  }
  let person = if type_ is Some("Student" | "Professional") {
    { ..person, role: form.text("role"), back: number("back"), }
  } else {
    person
  }
  if type_ == Some("Professional") && event.independent_instructors {
    { ..person, independent: form.text("independent") == Some("1"), }
  } else {
    person
  }
}

///|
/// Why they can't be saved, if they can't.
fn person_errors(
  db : @db.Db,
  person : @rows.Person,
) -> Array[@web.FieldError] raise {
  let errors : Array[@web.FieldError] = []
  let wrong = (field, message) => errors.push({ field, message, })
  let me : @db.Value = Integer(person.id)
  if @web.is_blank(person.name) {
    wrong("name", "can't be blank")
  }
  if db.count(
      "SELECT count(*) FROM people WHERE name = ? AND type IS ? AND id <> ?",
      [Text(person.name), @db.opt_text(person.type_), me],
    ) >
    0 {
    wrong("name", "has already been taken")
  }
  if person.back is Some(back) &&
    db.count("SELECT count(*) FROM people WHERE back = ? AND id <> ?", [
      Integer(back),
      me,
    ]) >
    0 {
    wrong("back", "has already been taken")
  }
  for word in ["&", " and "] {
    if person.name.contains(word) {
      wrong("name", "only one name per person")
    }
  }
  if is_student(person) && person.level_id is None {
    wrong("level", "can't be blank")
  }
  let studio : @rows.Studio? = match person.studio_id {
    Some(id) => @rows.by_id(db, id)
    None => None
  }
  if studio is None {
    wrong("studio", "must exist")
  }
  errors
}

///|
fn Site::person_create(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Answer raise {
  let form = params.expect("person")
  // As in showcase, a new instructor isn't marked independent until they're edited.
  let event = { ..self.event(), independent_instructors: false, }
  let person = self.with_package(
    self.change_person(@rows.Row::blank(), form, event),
  )
  if person.studio_id is Some(id) {
    let _ : @rows.Studio = find(self.db, id)
  }
  let source = params.get("source")
  let errors = person_errors(self.db, person)
  if !errors.is_empty() {
    let types = match person.studio_id {
      None | Some(0) => staff_types
      Some(_) => studio_types
    }
    return page
      .showing(
        person_new(
          self,
          self.person_form(None, person, errors, types~, typed=form, source?),
        ),
      )
      .answer(self, status=422)
  }
  let id = self.db.transaction(() => {
    let id = @rows.insert(self.db, person)
    self.save_options(id, form, [])
    id
  })
  self.redirect(
    if source == Some("settings") {
      self.staff_settings_path()
    } else {
      self.person_path(id)
    },
    notice="\{display_name(person.name)} was successfully added.",
  )
}

///|
/// Keeps two people from being in the same heat: each is told to avoid the other, and those they
/// avoided before no longer avoid them.
fn Site::avoid(
  self : Site,
  person : @rows.Person,
  other : Int64?,
) -> Unit raise {
  if person.exclude_id == other {
    return
  }
  let set = (id : Int64, whom : Int64?) => {
    let was : @rows.Person = find(self.db, id)
    ignore(@rows.update(self.db, was, { ..was, exclude_id: whom, }))
  }
  if person.exclude_id is Some(before) {
    set(before, None)
  }
  if other is Some(other) {
    let theirs : @rows.Person = find(self.db, other)
    if theirs.exclude_id is Some(before) {
      set(before, None)
    }
    set(other, Some(person.id))
  }
}

///|
/// When they can come: "<2025-03-07T12:00" is before then.
fn availability(params : @web.Params) -> String? {
  let get = name => params.get(name).unwrap_or("")
  match params.get("avail_direction") {
    None | Some("*") => None
    Some(when) => Some("\{when}\{get("avail_date")}T\{get("avail_time")}")
  }
}

///|
fn Site::person_update(
  self : Site,
  page : Page,
  id : Int64,
  request : @web.Request,
) -> Answer raise {
  let params = request.params
  let was : @rows.Person = find(self.db, id)
  let form = params.expect("person")
  let start = self.with_package(was)
  // A judge's page sends only the dancer they're not to judge.
  let person = if form.text("exclude_id") is Some(other) &&
    form.text("name") is None {
    { ..start, exclude_id: @web.cast_int(other), }
  } else {
    self.change_person(start, form, self.event())
  }
  let person = { ..person, available: availability(params), }
  let errors = person_errors(self.db, person)
  self.db.transaction(() => {
    // As in showcase, whom they avoid changes even if the rest can't be saved.
    self.avoid(was, form.int("exclude_id").unwrap_or(None))
    if errors.is_empty() {
      let had : Array[@rows.PersonOption] = @rows.select(
        self.db,
        "WHERE person_id = ? ORDER BY id",
        [Integer(id)],
      )
      if was.package_id != person.package_id {
        self.drop_included(was, person.package_id)
      }
      // Those they avoided may have been changed just now, but not they themselves.
      ignore(@rows.update(self.db, was, person))
      self.save_options(id, form, had)
      self.save_answers(person, form.under("answers_attributes"))
    }
  })
  if request.header("accept") == Some("application/json") {
    // For a judge's page, which only looks at whom they avoid.
    return {
      response: @web.Response::json(
        Json::object(
          Map([
            ("id", Json::number(id.to_double())),
            (
              "exclude_id",
              match person.exclude_id {
                Some(other) => Json::number(other.to_double())
                None => Json::null()
              },
            ),
          ]),
        ).stringify(),
        status=if errors.is_empty() { 200 } else { 422 },
      ),
      broadcasts: [],
    }
  }
  let return_to = params.get("return_to")
  if !errors.is_empty() {
    return self
      .person_edit_page(page, id, person, errors, return_to, typed=form)
      .answer(self, status=422)
  }
  self.redirect(
    return_to.bind(own_page).unwrap_or(self.person_path(id)),
    notice="\{display_name(person.name)} was successfully updated.",
  )
}

///|
/// Takes back the options that came with the package they had and don't with their new one, unless
/// they have a table for it.
fn Site::drop_included(
  self : Site,
  was : @rows.Person,
  now : Int64?,
) -> Unit raise {
  self.db.exec(
    (
      #|DELETE FROM person_options WHERE table_id IS NULL AND id IN (
      #|  SELECT min(id) FROM person_options WHERE person_id = ?1
      #|    AND option_id IN (SELECT option_id FROM package_includes WHERE package_id = ?2)
      #|    AND option_id NOT IN (SELECT option_id FROM package_includes WHERE package_id = ?3)
      #|  GROUP BY option_id)
    ),
    [Integer(was.id), @db.opt_int(was.package_id), Integer(now.unwrap_or(-1))],
  )
}

///|
/// Gives them as many of each option as the form says, at the table it says. `had`: those they had
/// before anything was saved.
fn Site::save_options(
  self : Site,
  id : Int64,
  form : @web.Fields,
  had : Array[@rows.PersonOption],
) -> Unit raise {
  let wanted = form.under("options")
  let tables = form.under("option_tables")
  for
    option in self.menu(
      "SELECT id, name FROM billables WHERE type = 'Option' ORDER BY id",
      [],
    ) {
    let option_id = @web.cast_int(option.0).unwrap_or(0)
    let want = wanted.int(option.0).unwrap_or(None).unwrap_or(0).to_int()
    let table_id = tables.int(option.0).unwrap_or(None)
    if table_id is Some(table) &&
      self.db.value("SELECT option_id FROM tables WHERE id = ?", [
        Integer(table),
      ]) !=
      Integer(option_id) {
      raise Invalid("That table isn't for \{option.1}.")
    }
    let has = had.filter(o => o.option_id == option_id)
    for i, one in has {
      if i < want {
        ignore(@rows.update(self.db, one, { ..one, table_id, }))
      } else {
        ignore(destroy(self.db, "person_options", [one.id]))
      }
    }
    for _ in has.length()..<want {
      let new : @rows.PersonOption = @rows.Row::blank()
      ignore(
        @rows.insert(self.db, { ..new, person_id: id, option_id, table_id, }),
      )
    }
  }
}

///|
/// Saves their answers, and forgets those to questions that no longer apply.
fn Site::save_answers(
  self : Site,
  person : @rows.Person,
  form : @web.Fields,
) -> Unit raise {
  let asked = self.questions(
    person.id,
    person.package_id,
    self.options_of(person.id),
  )
  self.db.exec(
    "DELETE FROM answers WHERE person_id = ? AND question_id NOT IN (SELECT value FROM json_each(?))",
    [
      Integer(person.id),
      Text("[\{asked.map(a => a.question.id.to_string()).join(",")}]"),
    ],
  )
  for key in form.keys() {
    let sent = form.under(key)
    guard sent.int("question_id") is Some(Some(question_id)) else { continue }
    let answer_value = match sent.text("answer_value") {
      Some(text) if !@web.is_blank(text) => Some(text)
      _ => None
    }
    let was : @rows.Answer? = @rows.first(
      self.db,
      "WHERE person_id = ? AND question_id = ?",
      [Integer(person.id), Integer(question_id)],
    )
    match was {
      Some(was) => ignore(@rows.update(self.db, was, { ..was, answer_value, }))
      None if answer_value is Some(_) &&
        self.db.count("SELECT count(*) FROM questions WHERE id = ?", [
          Integer(question_id),
        ]) >
        0 => {
        let new : @rows.Answer = @rows.Row::blank()
        ignore(
          @rows.insert(self.db, {
            ..new,
            person_id: person.id,
            question_id,
            answer_value,
          }),
        )
      }
      None => ()
    }
  }
}

///|
/// The heats they lead or follow in.
fn Site::heats_of(self : Site, id : Int64) -> Array[@rows.Heat] raise {
  @rows.select(
    self.db,
    "WHERE entry_id IN (SELECT id FROM entries WHERE lead_id = ?1 OR follow_id = ?1) ORDER BY id",
    [Integer(id)],
  )
}

///|
/// Removes someone, and with them their heats and scores. Once the event is locked their heats are
/// scratched instead, but for those that have been scored; asked again, they're put back.
fn Site::person_destroy(self : Site, id : Int64) -> Answer raise {
  let person : @rows.Person = find(self.db, id)
  let event = self.event()
  let back = self.studio_path(person.studio_id.unwrap_or(0))
  if !event.locked {
    let scored = self.db.transaction(() => destroy(self.db, "people", [id]))
    let done = self.redirect(
      back,
      status=303,
      notice="\{display_name(person.name)} was successfully removed.",
    )
    return {
      ..done,
      broadcasts: if scored {
        [self.score_update()]
      } else {
        []
      },
    }
  }
  let heats = self.heats_of(id)
  let number = (h : @rows.Heat) => h.number.unwrap_or(0)
  let scratched = heats.filter(h => number(h) < 0)
  let (change, notice) = if !scratched.is_empty() {
    (scratched, "\{scratched.length()} heats successfully restored.")
  } else {
    let scored = Map::from_iter(
      self.db
      .query(
        "SELECT DISTINCT h.number FROM scores s JOIN heats h ON h.id = s.heat_id WHERE coalesce(s.value, s.comments, s.good, s.bad) IS NOT NULL",
        [],
      )
      .iter()
      .filter_map(r => r[0].real().map(n => (n, ()))),
    )
    let planned = heats.filter(h => number(h) > 0)
    let free = planned.filter(h => !scored.contains(number(h)))
    let kept = planned.length() - free.length()
    let said = "\{free.length()} heats successfully scratched."
    (
      free,
      if kept > 0 {
        "\{said} \{kept} scored heats were not scratched."
      } else {
        said
      },
    )
  }
  self.db.transaction(() => {
    for heat in change {
      ignore(
        @rows.update(self.db, heat, { ..heat, number: Some(-number(heat)), }),
      )
    }
  })
  let done = self.redirect(back, status=303, notice~)
  // The counter goes by which heats there are, once judging has started.
  let judged = !change.is_empty() &&
    self.db.count("SELECT EXISTS (SELECT 1 FROM scores)", []) > 0
  {
    ..done,
    broadcasts: if judged {
      [self.counter_update(event)]
    } else {
      []
    },
  }
}
