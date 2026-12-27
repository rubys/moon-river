///|
/// The agenda's page.
priv struct AgendaPage {
  rows : Array[AgendaRow]
  times : Timetable
  event : @rows.Event
  /// What can't be done, if something was tried.
  alert : String?
  settings : AgendaSettings?
}

///|
/// Heat settings, shown at the bottom of the agenda when asked for.
priv struct AgendaSettings {
  form : @web.Form
  ages : Int64
  levels : Int64
  /// Whether there are heats to check against the limit.
  check : Bool
}

///|
fn AgendaPage::entries(self : AgendaPage) -> Int64 {
  self.times.sections.fold(init=0L, (n, s) => n + entries_in(s.heats))
}

///|
fn AgendaPage::heats(self : AgendaPage) -> Int32 {
  self.times.sections.fold(init=0, (n, s) => n + once(s.heats).length())
}

///|
/// The day and time columns of a row: a day of the week, unless it's all in one, then the times.
fn AgendaPage::when(
  self : AgendaPage,
  site : Site,
  row : AgendaRow,
) -> Array[String] {
  let day = if self.times.oneday { [] } else { [()] }
  match (self.times.starts.get(row.key), self.times.finishes.get(row.key)) {
    (Some(start), Some(finish)) =>
      [
        ..day.map(_ => weekdays[weekday(start / DAY).to_int()]),
        site.clock(start),
        site.clock(finish),
      ]
    _ =>
      match row.item.day {
        Some(text) if !@web.is_blank(text) => day.map(_ => text)
        _ => []
      }
  }
}

///|
fn Site::agenda_page(
  self : Site,
  settings~ : Bool = false,
  alert? : String,
) -> AgendaPage raise {
  let times = self.timetable()
  let settings = if settings {
    Some({
      form: { model: "event", errors: [], },
      ages: self.db.count("SELECT count(*) FROM ages", []),
      levels: self.db.count("SELECT count(*) FROM levels", []),
      check: self.db.count("SELECT count(*) FROM heats WHERE number >= 0", []) >
      0,
    })
  } else {
    None
  }
  { rows: times.rows(), times, event: self.event(), alert, settings, }
}

///|
fn Site::categories_index(
  self : Site,
  page : Page,
  settings~ : Bool,
) -> Page raise {
  page.showing(categories_index(self, page, self.agenda_page(settings~)))
}

///|
/// The kinds of heats: which columns of a dance have the category of each, and that of professionals.
let kinds : Array[(String, String, String)] = [
  ("Closed", "closed_category_id", "pro_closed_category_id"),
  ("Open", "open_category_id", "pro_open_category_id"),
  ("Solo", "solo_category_id", "pro_solo_category_id"),
  ("Multi", "multi_category_id", "pro_multi_category_id"),
]

///|
/// A dance to choose in a category's form.
priv struct DanceChoice {
  name : String
  chosen : Bool
  /// Where it is on the entry form, if that's arranged.
  place : (Int64, Int64)?
}

///|
/// The form of a category, or of a later part of one, which only has when it starts and how long it is.
priv struct CategoryForm {
  item : Item
  form : @web.Form
  event : @rows.Event
  /// The day it's on, as an example of what to enter.
  day : String
  kinds : Array[(String, String, Array[DanceChoice])]
  columns : Int64?
}

///|
fn CategoryForm::is_new(self : CategoryForm) -> Bool {
  self.item.category.id == 0
}

///|
/// The days of the event, if it has dates from one to another.
fn CategoryForm::dates(self : CategoryForm) -> Array[(String, String)] {
  let date = self.event.date.unwrap_or("")
  if date.has_prefix(first_day(date).unwrap_or("?")) && date.contains(" -") {
    days_of(date).map(d => (d, d))
  } else {
    []
  }
}

///|
/// Whether the event's date starts with one as 2025-03-07.
fn has_day(event : @rows.Event) -> Bool {
  let date = event.date.unwrap_or("")
  first_day(date) is Some(day) && date.has_prefix(day)
}

///|
fn item_of(category : @rows.Category, extension : @rows.CatExtension?) -> Item {
  match extension {
    Some(part) =>
      {
        category,
        extension,
        name: part_name(category, part),
        order: part.order.unwrap_or(0),
        day: part.day,
        time: part.time,
        duration: part.duration,
      }
    None =>
      {
        category,
        extension,
        name: category.name,
        order: category.order.unwrap_or(0),
        day: category.day,
        time: category.time,
        duration: category.duration,
      }
  }
}

///|
/// The category, or the part of one if that's what's asked for: they're numbered separately.
fn Site::item(self : Site, id : Int64, part~ : Bool) -> Item raise {
  if part {
    let extension : @rows.CatExtension = find(self.db, id)
    item_of(find(self.db, extension.category_id), Some(extension))
  } else {
    item_of(find(self.db, id), None)
  }
}

///|
/// The category a dance has for a kind of heats, and that for professionals.
fn dance_kind(dance : @rows.Dance, kind : String) -> (Int64?, Int64?) {
  match kind {
    "Closed" => (dance.closed_category_id, dance.pro_closed_category_id)
    "Open" => (dance.open_category_id, dance.pro_open_category_id)
    "Solo" => (dance.solo_category_id, dance.pro_solo_category_id)
    _ => (dance.multi_category_id, dance.pro_multi_category_id)
  }
}

///|
fn with_kind(
  dance : @rows.Dance,
  kind : String,
  to : (Int64?, Int64?),
) -> @rows.Dance {
  let (own, pro) = to
  match kind {
    "Closed" =>
      { ..dance, closed_category_id: own, pro_closed_category_id: pro, }
    "Open" => { ..dance, open_category_id: own, pro_open_category_id: pro, }
    "Solo" => { ..dance, solo_category_id: own, pro_solo_category_id: pro, }
    _ => { ..dance, multi_category_id: own, pro_multi_category_id: pro, }
  }
}

///|
fn is_in(dance : @rows.Dance, kind : String, category : Int64) -> Bool {
  let (own, pro) = dance_kind(dance, kind)
  category != 0 && (own == Some(category) || pro == Some(category))
}

///|
fn Site::category_form(
  self : Site,
  item : Item,
  errors~ : Array[@web.FieldError] = [],
) -> CategoryForm raise {
  let event = self.event()
  let id = item.category.id
  let dances : Array[@rows.Dance] = @rows.select(
    self.db,
    "ORDER BY \"order\"",
    [],
  )
  // A hidden copy of a dance that isn't there is shown for itself.
  let choices = (multi : Bool, kind : String) => {
    let of = dances.filter(d => (d.heat_length is Some(_)) == multi)
    let shown = of.filter(d => !hidden(d))
    if id != 0 {
      for d in of {
        if !shown.any(s => s.name == d.name) {
          shown.push(d)
        }
      }
    }
    shown.map(d => {
      name: d.name,
      chosen: dances.any(x => x.name == d.name && is_in(x, kind, id)),
      place: match (d.row, d.col) {
        (Some(row), Some(col)) => Some((row, col))
        _ => None
      },
    })
  }
  let any = kind => {
    self.db.count("SELECT count(*) FROM heats WHERE category = ?", [Text(kind)]) >
    0
  }
  let shown = []
  if item.extension is None {
    if event.include_closed || any("Closed") {
      shown.push(("CLOSED CATEGORY", "Closed", choices(false, "Closed")))
    }
    if event.include_open || any("Open") {
      shown.push(("OPEN CATEGORY", "Open", choices(false, "Open")))
    }
    shown.push(("SOLOS CATEGORY", "Solo", choices(false, "Solo")))
    let multis = choices(true, "Multi")
    if !multis.is_empty() {
      shown.push(("MULTI CATEGORY", "Multi", multis))
    }
  }
  let day = if id == 0 { None } else { self.timetable().starts.get(item.name) }
  {
    item,
    form: {
      model: if item.extension is Some(_) {
        "cat_extension"
      } else {
        "category"
      },
      errors,
    },
    event,
    day: day
    .map(at => weekdays[weekday(at / DAY).to_int()])
    .unwrap_or("Saturday"),
    kinds: shown,
    columns: self.db.value("SELECT max(col) FROM dances", []).int(),
  }
}

///|
fn Site::category_new(self : Site, page : Page) -> Page raise {
  let form = self.category_form(item_of(@rows.Row::blank(), None))
  page.showing(category_page(self, form))
}

///|
/// The form of a category that's there. It takes times as 14:30, and days as dates, once the event has
/// a date.
fn Site::category_edit(
  self : Site,
  page : Page,
  id : Int64,
  part~ : Bool,
) -> Page raise {
  let form = self.category_form(self.item(id, part~))
  page.showing(category_page(self, form.as_fields()))
}

///|
fn CategoryForm::as_fields(self : CategoryForm) -> CategoryForm {
  let time = match self.item.time {
    Some(time) if has_day(self.event) && !@web.is_blank(time) =>
      if time.length() > 4 &&
        time[time.length() - 5:].to_owned() is end &&
        end is ['0'..<='9', '0'..<='9', ':', ..] &&
        is_clock(end) {
        Some(time)
      } else {
        time_of_day(time).map(at => {
          let two = (n : Int64) => n.to_string().pad_start(2, '0')
          "\{two(at / 3600)}:\{two(at % 3600 / 60)}"
        })
      }
    time => time
  }
  let day = match self.item.day.bind(weekday_named) {
    Some(wanted) =>
      self
      .dates()
      .iter()
      .map(d => d.0)
      .find_first(d => day_number(d).map(weekday) == Some(wanted))
    None => None
  }
  let day = if day is Some(_) { day } else { self.item.day }
  { ..self, item: { ..self.item, day, time, }, }
}

///|
/// The category as the form has it. Ballrooms, heat size and where it's split only count if they're
/// said to be its own.
fn change_category(was : @rows.Category, form : @web.Fields) -> @rows.Category {
  let custom = form.text("customize") == Some("1")
  let int = (field, was : Int64?) => form.int(field).unwrap_or(was)
  let own = (field, was : Int64?) => if custom { int(field, was) } else { None }
  let text = (field, was : String?) => {
    match form.text(field) {
      Some(text) => Some(text)
      None => was
    }
  }
  let money = (field, was : @db.Money?) => {
    match form.text(field) {
      Some(typed) => @db.cast_money(typed)
      None => was
    }
  }
  let checked = (field, was : Bool) => {
    match form.text(field) {
      Some(value) => value == "1"
      None => was
    }
  }
  {
    ..was,
    name: form.text("name").map(@web.strip).unwrap_or(was.name),
    day: text("day", was.day),
    time: text("time", was.time),
    duration: int("duration", was.duration),
    ballrooms: own("ballrooms", was.ballrooms),
    max_heat_size: own("max_heat_size", was.max_heat_size),
    split: if custom {
      text("split", was.split)
    } else {
      Some("")
    },
    cost_override: money("cost_override", was.cost_override),
    studio_cost_override: money(
      "studio_cost_override",
      was.studio_cost_override,
    ),
    routines: match form.text("routines") {
      Some(value) => Some(value == "1")
      None => was.routines
    },
    pro: checked("pro", was.pro),
    use_category_scoring: checked(
      "use_category_scoring",
      was.use_category_scoring,
    ),
  }
}

///|
fn Site::category_errors(
  self : Site,
  category : @rows.Category,
) -> Array[@web.FieldError] raise {
  if @web.is_blank(category.name) {
    return [{ field: "name", message: "can't be blank", }]
  }
  // One without dances, such as a break, may have the name of another.
  let id : @db.Value = Integer(category.id)
  let taken = self.db.count(
      "SELECT count(*) FROM categories WHERE name = ? AND id <> ?",
      [Text(category.name), id],
    ) >
    0
  let dances = () => {
    self.db.count(
      "SELECT (SELECT count(*) FROM dances WHERE ?1 IN (open_category_id, closed_category_id, solo_category_id, multi_category_id, pro_open_category_id, pro_closed_category_id, pro_solo_category_id, pro_multi_category_id)) + (SELECT count(*) FROM solos WHERE category_override_id = ?1)",
      [id],
    ) >
    0
  }
  if taken && dances() {
    [{ field: "name", message: "has already been taken", }]
  } else {
    []
  }
}

///|
/// The last place in the agenda.
fn Site::last_item(self : Site) -> Int64 raise {
  self.db
  .value(
    "SELECT max(\"order\") FROM (SELECT \"order\" FROM categories UNION ALL SELECT \"order\" FROM cat_extensions)",
    [],
  )
  .int()
  .unwrap_or(0)
}

///|
fn Site::category_create(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Answer raise {
  let form = params.expect("category")
  let category = {
    ..change_category(@rows.Row::blank(), form),
    order: Some(self.last_item() + 1),
  }
  let errors = self.category_errors(category)
  if !errors.is_empty() {
    let form = self.category_form(item_of(category, None), errors~)
    return page.showing(category_page(self, form)).answer(self, status=422)
  }
  let moved = self.db.transaction(() => {
    let id = @rows.insert(self.db, category)
    self.fill_category({ ..category, id, }, form, converted=false)
  })
  self.category_saved("\{category.name} was successfully created.", moved)
}

///|
fn Site::category_update(
  self : Site,
  page : Page,
  id : Int64,
  params : @web.Params,
  part~ : Bool,
) -> Answer raise {
  let item = self.item(id, part~)
  let done = (name, moved) => {
    self.category_saved("\{name} was successfully updated.", moved)
  }
  if item.extension is Some(was) {
    let form = params.expect("cat_extension")
    let text = (field, was : String?) => {
      match form.text(field) {
        Some(text) => Some(text)
        None => was
      }
    }
    let part = {
      ..was,
      day: text("day", was.day),
      time: text("time", was.time),
      duration: form.int("duration").unwrap_or(was.duration),
    }
    ignore(self.db.transaction(() => @rows.update(self.db, was, part)))
    return done(item.name, false)
  }
  let form = params.expect("category")
  let was = item.category
  let category = change_category(was, form)
  let errors = self.category_errors(category)
  if !errors.is_empty() {
    let form = self.category_form(item_of(category, None), errors~).as_fields()
    return page.showing(category_page(self, form)).answer(self, status=422)
  }
  let moved = self.db.transaction(() => {
    let more = self.make_parts(was, category)
    ignore(@rows.update(self.db, was, category))
    let converted = category.pro != was.pro ||
      category.routines.unwrap_or(false) != was.routines.unwrap_or(false)
    let moved = self.fill_category(category, form, converted~)
    if more {
      self.renumber(self.timetable(), self.timetable().rows())
      self.start_parts()
    }
    moved
  })
  done(category.name, moved)
}

///|
/// Back to the agenda. `moved`: heats are of another dance now, which the counter shows once judging
/// has started.
fn Site::category_saved(
  self : Site,
  notice : String,
  moved : Bool,
) -> Answer raise {
  let event = self.event()
  let told = moved &&
    event.locked &&
    self.db.count("SELECT count(*) FROM scores", []) > 0
  {
    ..self.redirect(self.categories_path(), notice~),
    broadcasts: if told {
      [self.counter_update(event)]
    } else {
      []
    },
  }
}

///|
/// Gives a category as many later parts as its heats need: `10, 20` is ten heats, then parts of
/// twenty. Returns whether there are more than there were.
fn Site::make_parts(
  self : Site,
  was : @rows.Category,
  category : @rows.Category,
) -> Bool raise {
  let parts : Array[@rows.CatExtension] = @rows.select(
    self.db,
    "WHERE category_id = ? ORDER BY part",
    [Integer(was.id)],
  )
  let split = category.split.unwrap_or("")
  if @web.is_blank(split) && parts.is_empty() {
    return false
  }
  let names = [was.name, ..parts.map(p => part_name(was, p))]
  let left = self.timetable().sections
    .filter(s => names.contains(base_name(s.key)))
    .fold(init=0L, (n, s) => n + s.heats.length().to_int64())
  self.fit_parts(was.id, parts, split, left).length() > parts.length()
}

///|
/// Makes or removes a category's later parts, so that it has those that this many heats fill.
fn Site::fit_parts(
  self : Site,
  category : Int64,
  parts : Array[@rows.CatExtension],
  split : String,
  heats : Int64,
) -> Array[@rows.CatExtension] raise {
  let sizes = split_sizes(split)
  let mut left = heats
  let mut needed = 0
  while !sizes.is_empty() {
    let size = sizes.remove(0)
    if size >= left || size <= 0 {
      break
    }
    needed += 1
    left -= size
    if sizes.is_empty() {
      sizes.push(size)
    }
  }
  if parts.length() > needed {
    ignore(
      destroy(
        self.db,
        "cat_extensions",
        parts[needed:].iter().map(p => p.id).to_array(),
      ),
    )
  }
  let fitted = parts.iter().take(needed).to_array()
  for n in parts.length()..<needed {
    let part : @rows.CatExtension = {
      ..@rows.Row::blank(),
      category_id: category,
      order: Some(self.last_item() + 1),
      part: Some(n.to_int64() + 2),
    }
    fitted.push({ ..part, id: @rows.insert(self.db, part), })
  }
  fitted
}

///|
/// Puts the dances that are checked in the category, and takes out those that aren't. One that's in it
/// already stays as it is, whether that's the dance or a hidden copy: its heats are there because of
/// that. `converted`: what the category is for has changed, so its dances change to match.
/// Returns whether any heats are of another dance now.
fn Site::fill_category(
  self : Site,
  category : @rows.Category,
  form : @web.Fields,
  converted~ : Bool,
) -> Bool raise {
  let mut moved = false
  let by_agenda = self.event().agenda_based_entries
  let own = by_agenda && category.routines == Some(true)
  if by_agenda && !own {
    moved = self.return_copies(category)
  }
  let id = category.id
  // In the category for this kind, for everyone or for professionals.
  let put = (dance : @rows.Dance, kind : String) => {
    let (all, pro) = dance_kind(dance, kind)
    let without = (at : Int64?) => if at == Some(id) { None } else { at }
    with_kind(
      dance,
      kind,
      if category.pro {
        (without(all), Some(id))
      } else {
        (Some(id), without(pro))
      },
    )
  }
  let take = (dance : @rows.Dance, kind : String) => {
    let (all, pro) = dance_kind(dance, kind)
    let without = (at : Int64?) => if at == Some(id) { None } else { at }
    with_kind(dance, kind, (without(all), without(pro)))
  }
  let kept = form.under("include")
  for kind in ["Open", "Closed", "Solo", "Multi"] {
    let shown = kept.under(kind)
    for name in shown.keys() {
      let same : Array[@rows.Dance] = @rows.select(
        self.db,
        "WHERE name = ? ORDER BY id",
        [Text(name)],
      )
      let members = same.filter(d => is_in(d, kind, id))
      let checked = shown.text(name).bind(@web.cast_int).unwrap_or(0) != 0
      if !checked {
        for dance in members {
          if own && hidden(dance) {
            self.remove_copy(dance)
          } else {
            ignore(@rows.update(self.db, dance, take(dance, kind)))
          }
        }
      } else if members.is_empty() || converted {
        if own && kind != "Multi" {
          let agenda = agenda(self.db)
          let mains = members.filter(d => !hidden(d))
          let moving = []
          for dance in mains {
            moving.append(self.heats_within(agenda, dance, kind, id))
            ignore(@rows.update(self.db, dance, take(dance, kind)))
          }
          let copies = members.filter(hidden)
          let first = match copies {
            [first, ..] => {
              for copy in copies {
                ignore(@rows.update(self.db, copy, put(copy, kind)))
              }
              first.id
            }
            [] => {
              let main = same.iter().find_first(d => !hidden(d))
              let last = self.db
                .value("SELECT min(\"order\") FROM dances", [])
                .int()
                .unwrap_or(0)
              let copy : @rows.Dance = {
                ..@rows.Row::blank(),
                name,
                order: Some(@cmp.minimum(last, 0) - 1),
                limit: main.bind(d => d.limit),
                cost_override: main.bind(d => d.cost_override),
              }
              @rows.insert(self.db, put(copy, kind))
            }
          }
          for heat in moving {
            let was : @rows.Heat = find(self.db, heat)
            ignore(@rows.update(self.db, was, { ..was, dance_id: first, }))
            moved = true
          }
        } else {
          let chosen = if members.is_empty() {
            same.filter(d => !hidden(d))
          } else {
            members
          }
          for dance in chosen {
            ignore(@rows.update(self.db, dance, put(dance, kind)))
          }
        }
      }
    }
  }
  moved
}

///|
/// The heats of a dance, of one kind, that are in a category.
fn Site::heats_within(
  self : Site,
  agenda : Agenda,
  dance : @rows.Dance,
  kind : String,
  category : Int64,
) -> Array[Int64] raise {
  self.db
  .query(
    "SELECT h.id, \{PRO}, (SELECT category_override_id FROM solos s WHERE s.heat_id = h.id LIMIT 1) FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE h.dance_id = ? AND h.category = ? ORDER BY h.id",
    [Integer(dance.id), Text(kind)],
  )
  .filter(r => {
    let heat = {
      number: 0,
      category: kind,
      dance: dance.id,
      pro: r[1].bool(),
      own: r[2].int(),
    }
    agenda.place(heat).map(p => p.category) == Some(category)
  })
  .filter_map(r => r[0].int())
}

///|
/// The dance that a hidden copy is of.
fn Site::whole_dance(self : Site, copy : @rows.Dance) -> Int64? raise {
  self.db
  .value(
    "SELECT id FROM dances WHERE name = ? AND \"order\" >= 0 ORDER BY id LIMIT 1",
    [Text(copy.name)],
  )
  .int()
}

///|
/// What a hidden copy has goes to the dance it's a copy of, and then the copy goes. Returns whether it
/// had heats.
fn Site::hand_over(
  self : Site,
  copy : @rows.Dance,
  whole : Int64,
) -> Bool raise {
  let ids : Array[@db.Value] = [Integer(whole), Integer(copy.id)]
  let heats : Array[@rows.Heat] = @rows.select(
    self.db,
    "WHERE dance_id = ? ORDER BY id",
    [Integer(copy.id)],
  )
  for heat in heats {
    ignore(@rows.update(self.db, heat, { ..heat, dance_id: whole, }))
  }
  self.db.exec(
    "UPDATE solos SET combo_dance_id = ? WHERE combo_dance_id = ?", ids,
  )
  self.db.exec("UPDATE songs SET dance_id = ? WHERE dance_id = ?", ids)
  self.db.exec(
    "UPDATE multis SET dance_id = ?1 WHERE dance_id = ?2 AND parent_id NOT IN (SELECT parent_id FROM multis WHERE dance_id = ?1)",
    ids,
  )
  ignore(destroy(self.db, "dances", [copy.id]))
  !heats.is_empty()
}

///|
/// Whether anything refers to a dance from this column.
fn Site::is_used(
  self : Site,
  dance : @rows.Dance,
  table : String,
  column : String,
) -> Bool raise {
  self.db.count("SELECT count(*) FROM \{table} WHERE \{column} = ?", [
    Integer(dance.id),
  ]) >
  0
}

///|
/// Removes a hidden copy that's no longer in its category, unless it has heats, or is the second dance
/// of a solo and there's no other to be that.
fn Site::remove_copy(self : Site, copy : @rows.Dance) -> Unit raise {
  if self.is_used(copy, "heats", "dance_id") {
    return
  }
  match self.whole_dance(copy) {
    Some(whole) => ignore(self.hand_over(copy, whole))
    None =>
      if !self.is_used(copy, "solos", "combo_dance_id") {
        ignore(destroy(self.db, "dances", [copy.id]))
      }
  }
}

///|
/// The hidden copies of dances in a category, for any kind. (A multi-dance's are its splits.)
fn Site::copies_in(
  self : Site,
  category : @rows.Category,
) -> Array[@rows.Dance] raise {
  let copies : Array[@rows.Dance] = @rows.select(
    self.db,
    "WHERE \"order\" < 0 AND heat_length IS NULL ORDER BY id",
    [],
  )
  copies.filter(d => kinds.any(k => is_in(d, k.0, category.id)))
}

///|
/// When a category no longer has dances of its own, their heats go back to the dances they're copies of.
fn Site::return_copies(self : Site, category : @rows.Category) -> Bool raise {
  let mut moved = false
  for copy in self.copies_in(category) {
    if self.whole_dance(copy) is Some(whole) && self.hand_over(copy, whole) {
      moved = true
    }
  }
  moved
}

///|
/// Removes a category. Dances and heats stay, but those that are its own copies of dances go, once
/// their heats are back with the dances.
fn Site::category_destroy(
  self : Site,
  id : Int64,
  part~ : Bool,
) -> Answer raise {
  let mut moved = false
  let item = self.item(id, part~)
  self.db.transaction(() => {
    if item.extension is Some(part) {
      ignore(destroy(self.db, "cat_extensions", [part.id]))
      return
    }
    if item.category.routines == Some(true) && self.event().agenda_based_entries {
      for copy in self.copies_in(item.category) {
        match self.whole_dance(copy) {
          Some(whole) => if self.hand_over(copy, whole) { moved = true }
          None =>
            if !self.is_used(copy, "heats", "dance_id") {
              ignore(destroy(self.db, "dances", [copy.id]))
            }
        }
      }
    }
    ignore(destroy(self.db, "categories", [id]))
  })
  let answer = self.category_saved(
    "\{item.name} was successfully removed.",
    moved,
  )
  { ..answer, response: { ..answer.response, status: 303, }, }
}

///|
/// Numbers heats from 1, as these rows have them. Those in no category come last, as the agenda shows
/// them. Scratched ones, whose numbers are negative, move along and stay scratched.
fn Site::renumber(
  self : Site,
  times : Timetable,
  rows : Array[AgendaRow],
) -> Unit raise {
  let numbers : Map[Double, Double] = Map([])
  let next = (number : Double) => {
    if !numbers.contains(number) {
      numbers[number] = numbers.length().to_double() + 1
    }
  }
  for row in rows {
    for slot in row.heats {
      next(slot.number)
    }
  }
  for slot in times.uncategorized {
    next(slot.number)
  }
  let heats = self.db.query(
    "SELECT id, number FROM heats WHERE number <> 0 ORDER BY abs(number)",
    [],
  )
  for r in heats {
    next(r[1].real().unwrap_or(0).abs())
  }
  for r in heats {
    guard r is [Integer(id), number, ..] && number.real() is Some(number) else {
      continue
    }
    let new = numbers.get(number.abs()).unwrap_or(0)
    let new = if number < 0 { -new } else { new }
    if new != number {
      self.db.exec("UPDATE heats SET number = ?, updated_at = ? WHERE id = ?", [
        Real(new),
        Text((self.db.now)()),
        Integer(id),
      ])
    }
  }
}

///|
/// Notes the heat each later part starts with, which is how a heat's part is known.
fn Site::start_parts(self : Site) -> Unit raise {
  let times = self.timetable()
  for item in times.items {
    guard item.extension is Some(part) else { continue }
    let first = times.sections
      .iter()
      .find_first(s => s.key == item.name)
      .bind(s => s.heats.get(0))
    self.db.exec("UPDATE cat_extensions SET start_heat = ? WHERE id = ?", [
      @db.opt_int(first.map(slot => slot.number.to_int64())),
      Integer(part.id),
    ])
  }
}

///|
/// Why a row can't be dragged to another's place, if it can't. A heat's part goes by its place in
/// its category, so a row can't pass another of the same category.
fn move_problem(
  rows : Array[AgendaRow],
  source : AgendaRow,
  from : Int32,
  to : Int32,
) -> String? {
  if source.heats.is_empty() {
    return None
  }
  let crossed = rows[@cmp.minimum(from, to):@cmp.maximum(from, to) + 1]
  crossed
  .iter()
  .find_first(row => {
    row.drag_id() != source.drag_id() &&
    !row.heats.is_empty() &&
    row.item.category.id == source.item.category.id
  })
  .map(row => {
    "\{source.name} can't move past \{row.name}: parts of a category need to stay in sequence."
  })
}

///|
/// Moves a row of the agenda to another's place, and its heats with it.
fn Site::category_drop(
  self : Site,
  page : Page,
  request : @web.Request,
) -> Answer raise {
  let times = self.timetable()
  let rows = times.rows()
  let at = name => {
    let id = request.params.get(name).unwrap_or("")
    rows.search_by(row => row.drag_id() == id)
  }
  let (problem, moved) = match (at("source"), at("target")) {
    _ if self.event().locked =>
      (Some("The agenda is locked; unlock it to rearrange the agenda."), None)
    (Some(from), Some(to)) => {
      let source = rows[from]
      match move_problem(rows, source, from, to) {
        None => {
          self.db.transaction(() => self.move_row(times, rows, from, to))
          (None, Some("\{source.name} was successfully moved."))
        }
        problem => (problem, None)
      }
    }
    _ => (Some("The agenda has changed; please try again."), None)
  }
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return self.redirect(self.categories_path())
  }
  let page = { ..page, notice: moved, }
  let update = {
    stream: "",
    action: "replace",
    target: "categories",
    content: categories_index(self, page, self.agenda_page(alert?=problem)),
  }
  { response: update.response(), broadcasts: [], }
}

///|
fn Site::move_row(
  self : Site,
  times : Timetable,
  rows : Array[AgendaRow],
  from : Int32,
  to : Int32,
) -> Unit raise {
  let source = rows.remove(from)
  rows.insert(to, source)
  self.renumber(times, rows)
  // What's stored follows the page, for Redo and for items without heats.
  let items : Array[Item] = []
  for row in rows {
    if !items.any(i => i.same(row.item)) {
      items.push(row.item)
    }
  }
  let places = items.map(i => i.order)
  places.sort()
  for i, item in items {
    if item.order != places[i] {
      let table = if item.extension is Some(_) {
        "cat_extensions"
      } else {
        "categories"
      }
      self.db.exec("UPDATE \{table} SET \"order\" = ? WHERE id = ?", [
        Integer(places[i]),
        Integer(item.category_or_part()),
      ])
    }
  }
  self.start_parts()
}

///|
/// Locks the agenda against large changes, or unlocks it. Locking notes every heat's number, to tell
/// which have changed since.
fn Site::lock_agenda(self : Site, return_to : String?) -> Answer raise {
  let was = self.event()
  let event = { ..was, locked: !was.locked, }
  self.db.transaction(() => {
    ignore(@rows.update(self.db, was, event))
    if event.locked {
      self.db.exec(
        "UPDATE heats SET prev_number = number WHERE prev_number <> number",
        [],
      )
    }
  })
  let to = match return_to {
    Some(path) if path.has_prefix("/") && !path.has_prefix("//") => path
    _ => self.categories_path()
  }
  self.redirect(
    to,
    notice="Agenda \{if event.locked { "" } else { "un" }}locked.",
  )
}

///|
/// Locks a category, or unlocks it. This is on the page of heats.
fn Site::lock_category(self : Site, id : Int64) -> Answer raise {
  let was : @rows.Category = find(self.db, id)
  let locked = !was.locked.unwrap_or(false)
  ignore(
    self.db.transaction(() => {
      @rows.update(self.db, was, { ..was, locked: Some(locked), })
    }),
  )
  let anchor = was.name
    .to_lower()
    .iter()
    .map(c => {
      match c {
        ' ' => "-"
        '&'
        | '('
        | ')'
        | '/'
        | ','
        | '\''
        | '!'
        | '+'
        | ':'
        | '?'
        | '='
        | '*'
        | '$'
        | ';'
        | '@' => c.to_string()
        _ => @web.percent(c.to_string())
      }
    })
    .join("")
  self.redirect(
    "\{self.heats_path()}#cat-\{anchor}",
    notice="Category \{was.name} \{if locked { "" } else { "un" }}locked.",
  )
}

///|
/// showcase's picture of a lock. Its name has a digest of what's in it, as showcase's build makes.
fn Site::padlock(self : Site, locked : Bool) -> String {
  let file = if locked { "closed-501fdd34" } else { "open-de6ebad1" }
  "\{self.assets}/assets/Padlock-bronze-\{file}.svg"
}
