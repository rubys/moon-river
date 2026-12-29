///|
/// Saving any of the settings puts these right: no limit is none, and closed heats without open
/// ones are scored as open ones are.
fn put_right(event : @rows.Event) -> @rows.Event {
  {
    ..event,
    dance_limit: if event.dance_limit == Some(0) {
      None
    } else {
      event.dance_limit
    },
    closed_scoring: if event.include_closed && !event.include_open {
      "="
    } else {
      event.closed_scoring
    },
  }
}

///|
/// What can be behind the counter.
const ART_KINDS = "image/apng,image/avif,image/gif,image/jpeg,image/png,image/svg+xml,image/webp,video/webm,video/mp4"

///|
/// What the settings' pages show.
priv struct Settings {
  event : @rows.Event
  form : @web.Form
  levels : Array[(String, String)]
  /// How many there are.
  ages : Int64
  judges : Array[@rows.Person]
  djs : Array[@rows.Person]
  emcees : Array[@rows.Person]
  art : Art?
  any_heats : Bool
  /// Dates such as someone might type.
  example : String
}

///|
/// What there is to put right after a setting was changed, on the Advanced page.
priv struct Resets {
  ages : Bool
  open : Bool
  closed : Bool
  scores : Bool
  feedback : Bool
}

///|
/// Levels that solos can start with: any but the first.
fn Settings::solo_levels(self : Settings) -> Array[(String, String)] {
  self.levels.iter().drop(1).to_array()
}

///|
fn Settings::location_rows(self : Settings) -> Int32 {
  let text = self.event.location.unwrap_or("")
  if @web.is_blank(text) {
    return 2
  }
  // A line break at the end doesn't start another line.
  let lines = text.split("\n").count()
  if text.has_suffix("\n") {
    lines
  } else {
    lines + 1
  }
}

///|
/// The first and last day, for two boxes that take a date. None if the event's date is something else.
fn Settings::days(self : Settings) -> (String?, String?)? {
  let date = self.event.date.unwrap_or("")
  if @web.is_blank(date) {
    return Some((None, None))
  }
  let is_day = (day : String) => {
    day.length() == 10 &&
    day
    .iter()
    .mapi((i, c) => if i is (4 | 7) { c == '-' } else { c is ('0'..<='9') })
    .all(ok => ok)
  }
  let (from, to) = @web.cut(date, " - ")
  match to {
    None if is_day(from) => Some((Some(from), Some(from)))
    Some(to) if is_day(from) && is_day(to) =>
      Some(
        (Some(from), Some(if to.lexical_compare(from) < 0 { from } else { to })),
      )
    _ => None
  }
}

///|
/// A colour, as a box for one needs it.
fn color(text : String) -> String {
  if text is ['#', .. rest] &&
    rest.length() == 6 &&
    rest.iter().all(c => c is ('0'..<='9' | 'a'..<='f' | 'A'..<='F')) {
    text.to_lower()
  } else {
    "#000000"
  }
}

///|
/// A weekend a week or two from now, both days of it in one month.
fn Site::next_weekend(self : Site) -> String {
  let today = (self.db.now)()[:10].to_owned()
  let mut day = next_day(today)
  while day_number(day).map(weekday) is Some(n) && n != 6 {
    day = next_day(day)
  }
  let week = (day : String) => {
    for _ in 0..<7; day = day {
      continue next_day(day)
    } nobreak {
      day
    }
  }
  day = week(day)
  if day[:7] != next_day(day)[:7] {
    day = week(day)
  }
  self.long_date("\{day} - \{next_day(day)}")
}

///|
fn Site::settings(
  self : Site,
  event : @rows.Event,
  errors : Array[@web.FieldError],
) -> Settings raise {
  let of = type_ => {
    (
      @rows.select(self.db, "WHERE type = ? ORDER BY name, id", [Text(type_)]) :
      Array[@rows.Person])
  }
  let levels : Array[@rows.Level] = @rows.select(self.db, "ORDER BY id", [])
  {
    event,
    form: { model: "event", errors, },
    levels: levels.map(l => (l.id.to_string(), l.name)),
    ages: self.db.count("SELECT count(*) FROM ages", []),
    judges: of("Judge"),
    djs: of("DJ"),
    emcees: of("Emcee"),
    art: self.art(),
    any_heats: self.db.count("SELECT count(*) FROM heats WHERE number >= 0", []) >
    0,
    example: self.next_weekend(),
  }
}

///|
fn Site::resets(self : Site, event : @rows.Event) -> Resets raise {
  let any = sql => self.db.count("SELECT EXISTS (SELECT 1 FROM \{sql})", []) > 0
  let feedback = category => scoring_for(event, category) is ("+" | "&" | "@")
  {
    ages: !event.track_ages &&
    (any("people WHERE age_id <> 1") || any("entries WHERE age_id <> 1")),
    open: !event.include_closed && any("heats WHERE category = 'Closed'"),
    closed: !event.include_open && any("heats WHERE category = 'Open'"),
    scores: any("scores WHERE coalesce(value, comments, good, bad) IS NOT NULL"),
    feedback: feedback("Open") || feedback("Closed"),
  }
}

///|
/// One of the settings' pages, as it is or with what was typed that can't be saved.
fn Site::settings_page(
  self : Site,
  page : Page,
  tab : String,
  event : @rows.Event,
  errors : Array[@web.FieldError],
) -> Page raise {
  if tab == "Prices" {
    return self.prices_page(page)
  }
  let s = self.settings(event, errors)
  let body = match tab {
    "Description" => settings_description(self, page, s)
    "Options" => settings_options(self, page, s)
    "Judging" => settings_judging(self, page, s)
    "Staff" => settings_staff(self, page, s)
    "Heats" => settings_heats(self, page, s)
    "Advanced" => settings_advanced(self, page, s, self.resets(event))
    _ => raise NotFound
  }
  {
    ..page.showing(body),
    above: Some(settings_tabs(tab)),
    main: "container mx-auto mt-10 px-5 flex",
  }
}

///|
/// Whether someone could tell a day by it: a date, or at least a month or a day of the week. (Rails asks Chronic, which knows more ways.)
fn is_date(text : String) -> Bool {
  @web.is_blank(text) ||
  first_day(text) is Some(_) ||
  half_typed(text) is Some(_) ||
  text
  .to_lower()
  .split(" ")
  .any(word => {
    let word = word.to_owned()
    weekday_named(word) is Some(_) ||
    (word.length() > 2 && months.iter().any(m => m.has_prefix(word))) ||
    word == "sept"
  })
}

///|
/// The event with what a form has of it: any of the settings, whichever page they're on.
fn change_event(
  was : @rows.Event,
  form : @web.Fields,
) -> (@rows.Event, Array[@web.FieldError]) {
  let text = (field, was : String) => form.text(field).unwrap_or(was)
  let some_text = (field, was : String?) => {
    match form.text(field) {
      Some(typed) => Some(typed)
      None => was
    }
  }
  let number = (field, was : Int64?) => form.int(field).unwrap_or(was)
  let whole = (field, was : Int64) => {
    form.int(field).unwrap_or(None).unwrap_or(was)
  }
  let flag = (field, was : Bool) => {
    form.text(field).map(v => v == "1").unwrap_or(was)
  }
  let date = match (form.text("start_date"), form.text("end_date")) {
    (Some(from), Some(to)) if !@web.is_blank(from) &&
      !@web.is_blank(to) &&
      from != to => Some("\{from} - \{to}")
    (Some(from), _) => Some(from)
    (None, _) => some_text("date", was.date)
  }
  let errors : Array[@web.FieldError] = []
  if date != was.date && !is_date(date.unwrap_or("")) {
    errors.push({ field: "date", message: "is missing or invalid", })
  }
  if form.file("counter_art") is Some(file) &&
    !ART_KINDS.split(",").any(kind => kind == file.content_type) {
    errors.push({ field: "counter_art", message: "Must be an image or video", })
  }
  let event = {
    ..change_prices(was, form),
    name: text("name", was.name),
    theme: some_text("theme", was.theme),
    location: some_text("location", was.location),
    date,
    heat_length: number("heat_length", was.heat_length),
    solo_length: number("solo_length", was.solo_length),
    column_order: whole("column_order", was.column_order),
    ballrooms: whole("ballrooms", was.ballrooms),
    heat_order: text("heat_order", was.heat_order),
    pro_am: text("pro_am", was.pro_am),
    intermix: flag("intermix", was.intermix),
    backnums: flag("backnums", was.backnums),
    track_ages: flag("track_ages", was.track_ages),
    include_open: flag("include_open", was.include_open),
    include_closed: flag("include_closed", was.include_closed),
    pro_heats: flag("pro_heats", was.pro_heats),
    agenda_based_entries: flag("agenda_based_entries", was.agenda_based_entries),
    independent_instructors: flag(
      "independent_instructors",
      was.independent_instructors,
    ),
    strict_scoring: flag("strict_scoring", was.strict_scoring),
    open_scoring: text("open_scoring", was.open_scoring),
    closed_scoring: text("closed_scoring", was.closed_scoring),
    solo_scoring: text("solo_scoring", was.solo_scoring),
    multi_scoring: text("multi_scoring", was.multi_scoring),
    judge_comments: flag("judge_comments", was.judge_comments),
    judge_recordings: flag("judge_recordings", was.judge_recordings),
    assign_judges: whole("assign_judges", was.assign_judges),
    student_judge_assignments: flag(
      "student_judge_assignments",
      was.student_judge_assignments,
    ),
    finalist: text("finalist", was.finalist),
    max_heat_size: number("max_heat_size", was.max_heat_size),
    dance_limit: number("dance_limit", was.dance_limit),
    heat_range_level: number("heat_range_level", was.heat_range_level),
    heat_range_age: number("heat_range_age", was.heat_range_age),
    heat_range_cat: number("heat_range_cat", was.heat_range_cat),
    counter_color: text("counter_color", was.counter_color),
    current_heat: number("current_heat", was.current_heat),
    solo_level_id: number("solo_level_id", was.solo_level_id),
    partnerless_entries: flag("partnerless_entries", was.partnerless_entries),
    table_size: number("table_size", was.table_size),
    font_family: text("font_family", was.font_family),
    font_size: text("font_size", was.font_size),
    include_times: flag("include_times", was.include_times),
    print_studio_heats: flag("print_studio_heats", was.print_studio_heats),
  }
  (put_right(event), errors)
}

///|
/// Marks given as places become letters, and the other way about, when how a kind of heat is scored changes. Returns whether any did.
fn Site::convert_scores(self : Site, category : String) -> Bool raise {
  let these = "value IN ('1', '2', '3', '4', 'GH', 'G', 'S', 'B') AND heat_id IN (SELECT id FROM heats WHERE category = ?)"
  let any = self.db.count("SELECT count(*) FROM scores WHERE \{these}", [
      Text(category),
    ]) >
    0
  self.db.exec(
    "UPDATE scores SET value = CASE value WHEN '1' THEN 'GH' WHEN '2' THEN 'G' WHEN '3' THEN 'S' WHEN '4' THEN 'B' WHEN 'GH' THEN '1' WHEN 'G' THEN '2' WHEN 'S' THEN '3' WHEN 'B' THEN '4' END, updated_at = ? WHERE \{these}",
    [Text((self.db.now)()), Text(category)],
  )
  any
}

///|
/// Nobody, whom students without a partner dance with, is a person of the event's own.
fn Site::add_nobody(self : Site) -> Unit raise {
  if self.db.count("SELECT count(*) FROM people WHERE id = 0", []) > 0 {
    return
  }
  let staff : @rows.Studio? = @rows.first(
    self.db,
    "WHERE name = 'Event Staff' ORDER BY id",
    [],
  )
  let studio = match staff {
    Some(staff) => staff.id
    None => {
      let new : @rows.Studio = @rows.Row::blank()
      @rows.insert(self.db, { ..new, name: "Event Staff", tables: Some(0), })
    }
  }
  let new : @rows.Person = @rows.Row::blank()
  let id = @rows.insert(self.db, {
    ..new,
    name: "Nobody",
    type_: Some("Student"),
    studio_id: Some(studio),
    level_id: self.db.value("SELECT min(id) FROM levels", []).int(),
    // Unless it's someone's: an event may have a Nobody of another kind.
    back: if self.db.count("SELECT count(*) FROM people WHERE back = 0", []) ==
      0 {
      Some(0)
    } else {
      None
    },
  })
  self.db.exec("UPDATE people SET id = 0 WHERE id = ?", [Integer(id)])
}

///|
/// Saves the event's settings, from whichever page, and goes back to it.
fn Site::save_event(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Answer raise {
  let form = params.expect("event")
  let asked = params.get("tab")
  if asked == Some("Categories") {
    return self.save_agenda_settings(form)
  }
  let was = self.event()
  let (event, errors) = change_event(was, form)
  let has = field => form.text(field) is Some(_)
  let tab = if asked is Some(tab) {
    Some(tab)
  } else if has("solo_level_id") {
    Some("Advanced")
  } else if has("max_heat_size") {
    Some("Heats")
  } else if has("heat_cost") {
    Some("Prices")
  } else if has("intermix") {
    Some("Options")
  } else if has("name") {
    Some("Description")
  } else {
    None
  }
  if !errors.is_empty() {
    return self
      .settings_page(page, tab.unwrap_or("Description"), event, errors)
      .answer(self, status=422)
  }
  let (scored, keep) = self.db.transaction(() => {
    ignore(@rows.update(self.db, was, event))
    let keep = match form.file("counter_art") {
      Some(file) => [self.attach("Event", was.id, file, name="counter_art")]
      None => []
    }
    if event.partnerless_entries && !was.partnerless_entries {
      self.add_nobody()
    }
    let converts = (was, now, category) => {
      now != was && now != "#" && self.convert_scores(category)
    }
    let open = converts(was.open_scoring, event.open_scoring, "Open")
    let multi = converts(was.multi_scoring, event.multi_scoring, "Multi")
    (open || multi, keep)
  })
  let answer = if has("table_size") {
    self.redirect(self.tables_path(), notice="Default table size updated.")
  } else {
    self.redirect(
      match tab {
        Some(tab) => self.settings_path(tab)
        None => "\{self.root}/event/settings"
      },
      notice="Event was successfully updated.",
    )
  }
  let broadcasts = []
  if event.current_heat != was.current_heat {
    broadcasts.push(self.counter_update(event))
  }
  if scored {
    broadcasts.push(self.score_update())
  }
  { response: { ..answer.response, keep, }, broadcasts, }
}

///|
/// The settings at the bottom of the agenda. The heats are made again if they go by one that changed.
fn Site::save_agenda_settings(self : Site, form : @web.Fields) -> Answer raise {
  let ours = [
    "heat_length", "solo_length", "max_heat_size", "dance_limit", "heat_range_level",
    "heat_range_age", "heat_range_cat",
  ]
  guard form.keys().iter().all(k => ours.contains(k)) else { raise NotFound }
  let was = self.event()
  let number = (field, was : Int64?) => form.int(field).unwrap_or(was)
  let event = put_right({
    ..was,
    heat_length: number("heat_length", was.heat_length),
    solo_length: number("solo_length", was.solo_length),
    max_heat_size: number("max_heat_size", was.max_heat_size),
    dance_limit: number("dance_limit", was.dance_limit),
    heat_range_level: number("heat_range_level", was.heat_range_level),
    heat_range_age: number("heat_range_age", was.heat_range_age),
    heat_range_cat: number("heat_range_cat", was.heat_range_cat),
  })
  let again = event.max_heat_size != was.max_heat_size ||
    event.heat_range_level != was.heat_range_level ||
    event.heat_range_age != was.heat_range_age ||
    event.heat_range_cat != was.heat_range_cat
  // Both or neither, so that the settings are always those the heats were made with.
  let scored = self.db.transaction(() => {
    ignore(@rows.update(self.db, was, event))
    again && !was.locked && self.schedule()
  })
  let saved = "Event was successfully updated."
  {
    ..self.redirect(
      "\{self.categories_path()}?settings=on",
      notice=if !again {
        saved
      } else if was.locked {
        "\{saved} The agenda is locked, so its heats are as they were."
      } else {
        "\{self.last_heat()} heats generated."
      },
    ),
    broadcasts: if scored {
      [self.score_update()]
    } else {
      []
    },
  }
}
