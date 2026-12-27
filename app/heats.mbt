///|
/// A part of the agenda's page: a run of heats, or a break.
priv struct HeatsSection {
  /// What it's called, which tells apart those of one category.
  key : String
  name : String
  /// None: what's in no category, or continues one, or is a level's.
  item : Item?
  /// Whether its category is locked, or the one it continues.
  locked : Bool
  heats : Array[Slot]
}

///|
/// A heat, with who's on the floor in each ballroom.
priv struct HeatShown {
  number : Double
  floors : Floors[Couple]
  at : Moment?
}

///|
/// The section whose heats are shown.
priv struct ShownSection {
  section : HeatsSection
  event : @rows.Event
  agenda : Agenda
  heats : Array[HeatShown]
  /// Whether heats, and couples, can be dragged.
  heats_move : Bool
  couples_move : Bool
  /// Whether it has nothing but solos.
  solos : Bool
  backs : Bool
  /// What the parts of a competition are called, by its dance.
  divisions : Map[Int64, String]
  studios : Map[Int64, String]
  /// Whether any heat of the event has a number, and there are any categories.
  numbered : Bool
  categories : Bool
}

///|
/// Which of the buttons above the agenda there are.
priv struct HeatsButtons {
  locked : Bool
  clean : Bool
  renumber : Bool
  undo : Bool
}

///|
/// Someone who's in a heat more than once, or isn't there for it (0 times).
priv struct Issue {
  number : Double
  person : Int64
  name : String
  times : Int32
}

///|
/// The agenda's page.
priv struct HeatsPage {
  event : @rows.Event
  times : Timetable
  sections : Array[HeatsSection]
  /// The section asked for, whether or not there is one.
  asked : String?
  shown : ShownSection?
  buttons : HeatsButtons
  issues : Array[Issue]
  /// How many couples a heat has, and which heats do.
  sizes : Array[(Int64, Array[Double])]
  solos : Array[Double]
  unscheduled : Int64
}

///|
/// What a section's called in links and ids.
fn section_slug(name : String) -> String {
  let out = StringBuilder()
  let mut between = false
  for c in name.to_lower() {
    if c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_') {
      out.write_char(c)
      between = false
    } else if !between {
      out.write_char('-')
      between = true
    }
  }
  out.to_string()
}

///|
fn HeatsSection::slug(self : HeatsSection) -> String {
  section_slug(self.key)
}

///|
fn HeatsSection::dom_id(self : HeatsSection) -> String {
  "cat-\{self.slug()}"
}

///|
fn HeatsSection::has(self : HeatsSection, number : Double) -> Bool {
  self.heats.any(slot => slot.number == number)
}

///|
/// The agenda's sections, in order. When levels are kept apart, each level has its own.
fn Site::heats_sections(
  self : Site,
  event : @rows.Event,
  times : Timetable,
) -> Array[HeatsSection] raise {
  let items = Map::from_iter(times.items.iter().map(i => (i.name, i)))
  let sections = times.sections.map(s => {
    let item = items.get(s.key)
    let of = match item {
      Some(item) => Some(item)
      None => items.get(base_name(s.key))
    }
    {
      key: s.key,
      name: if s.heats.is_empty() {
        s.item.map(i => i.name).unwrap_or(s.key)
      } else {
        s.key
      },
      item,
      locked: of.bind(i => i.category.locked) == Some(true),
      heats: s.heats,
    }
  })
  if event.heat_range_level != Some(0) {
    return sections
  }
  let level : Map[Double, Int64] = Map([])
  for
    r in self.db.query(
      "SELECT ifnull(h.number, 0), e.level_id FROM heats h JOIN entries e ON e.id = h.entry_id ORDER BY h.id",
      [],
    ) {
    if (r[0].real(), r[1].int()) is (Some(number), Some(id)) {
      level[number] = id
    }
  }
  let levels : Array[@rows.Level] = @rows.select(self.db, "ORDER BY id", [])
  let list = []
  for l in levels {
    for s in sections {
      let heats = s.heats.filter(slot => {
        level.get(slot.first.number) == Some(l.id)
      })
      if !heats.is_empty() {
        let key = "\{l.name} \{s.key}"
        list.push({ key, name: key, item: None, locked: false, heats, })
      }
    }
  }
  list
}

///|
fn Site::shown_section(
  self : Site,
  event : @rows.Event,
  times : Timetable,
  section : HeatsSection,
) -> ShownSection raise {
  let agenda = agenda(self.db)
  let slots = once(section.heats)
  let wanted = Map::from_iter(
    slots.iter().filter(s => s.number != 0).map(s => (s.number, ())),
  )
  let floors = if wanted.is_empty() {
    Map([])
  } else {
    self.placed_in(event, agenda, wanted)
  }
  if wanted.length() < slots.length() {
    let (late, _) = couples(self.db, "ifnull(number, 0) = 0", [])
    late.stable_sort_by((a, b) => {
      let key = (c : Couple) => (c.heat.dance_id, c.lead.back.unwrap_or(0))
      match key(a).compare(key(b)) {
        0 =>
          a.lead.type_.unwrap_or("").lexical_compare(b.lead.type_.unwrap_or(""))
        n => n
      }
    })
    floors[0] = [(None, late)]
  }
  let solos = floors
    .values()
    .all(floor => {
      floor
      .iter()
      .all(room => room.1.iter().all(c => c.heat.category == Some("Solo")))
    })
  let scheduled = section.heats.iter().any(s => s.number != 0)
  let category = section.item is Some(_) ||
    times.items.iter().any(i => i.name == base_name(section.key))
  let heats_move = scheduled &&
    (event.locked || section.locked || (category && solos))
  let count = sql => self.db.count(sql, [])
  {
    section,
    event,
    agenda,
    heats: slots.map(s => {
      number: s.number,
      floors: floors.get(s.number).unwrap_or([]),
      at: times.heat_starts.get(s.number),
    }),
    heats_move,
    couples_move: heats_move && !solos,
    solos,
    backs: event.backnums &&
    count(
      "SELECT EXISTS (SELECT 1 FROM entries e LEFT JOIN heats h ON h.entry_id = e.id WHERE h.category <> 'Solo') OR EXISTS (SELECT 1 FROM people WHERE back IS NOT NULL)",
    ) >
    0,
    divisions: names_by_id(
      self.db,
      "SELECT dance_id, name FROM multi_levels ORDER BY id DESC",
      [],
    ),
    studios: names_by_id(self.db, "SELECT id, name FROM studios", []),
    numbered: count("SELECT EXISTS (SELECT 1 FROM heats WHERE number > 0)") > 0,
    categories: !agenda.categories.is_empty(),
  }
}

///|
fn Site::heats_buttons(self : Site, event : @rows.Event) -> HeatsButtons raise {
  let any = sql => {
    !event.locked && self.db.count("SELECT EXISTS (\{sql})", []) > 0
  }
  {
    locked: event.locked,
    clean: any("SELECT 1 FROM heats WHERE number < 0"),
    // They're numbered from 1, without gaps.
    renumber: any(
      "SELECT 1 FROM (SELECT count(DISTINCT abs(number)) AS n, max(abs(number)) AS last, max(number <> CAST(number AS INTEGER)) AS part FROM heats WHERE number <> 0) WHERE n <> last OR part",
    ),
    undo: any(
      "SELECT 1 FROM heats WHERE number <> prev_number AND prev_number <> 0",
    ),
  }
}

///|
/// Who's in a heat more than once, or not there for one.
fn Site::heat_issues(self : Site, times : Timetable) -> Array[Issue] raise {
  let issues : Array[Issue] = []
  let names = names_by_id(self.db, "SELECT id, name FROM people", [])
  let add = (number, person, times) => {
    issues.push({
      number,
      person,
      name: display_name(names.get(person).unwrap_or("")),
      times,
    })
  }
  let heats = self.db.query(
    "SELECT h.number, h.id, e.lead_id, e.follow_id FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id WHERE h.number > 0 ORDER BY h.number, h.dance_id, coalesce(l.back, 0), coalesce(l.type, ''), h.id",
    [],
  )
  let on : Map[Double, Map[Int64, Int32]] = Map([])
  for r in heats {
    let floor = on.get_or_init(r[0].real().unwrap_or(0), () => Map([]))
    for person in [r[2].int(), r[3].int()] {
      if person is Some(id) && id != 0 {
        floor[id] = floor.get(id).unwrap_or(0) + 1
      }
    }
  }
  for number, floor in on {
    for person, times in floor {
      if times > 1 {
        add(number, person, times)
      }
    }
  }
  if !times.starts.is_empty() {
    let formations = self.on_floor()
    for person in self.limited() {
      for r in heats {
        let number = r[0].real().unwrap_or(0)
        let there = [
          r[2].int(),
          r[3].int(),
          ..formations
          .get(r[1].int().unwrap_or(0))
          .unwrap_or([])
          .map(id => Some(id)),
        ]
        if there.contains(Some(person.id)) &&
          !(times.heat_starts.get(number) is Some(at) && person.can(at)) {
          add(number, person.id, 0)
        }
      }
    }
  }
  issues.stable_sort_by((a, b) => a.number.compare(b.number))
  issues
}

///|
/// The agenda's page. Of the heats, it shows those of one section: `cat`, or where a heat is.
fn Site::heats_index(
  self : Site,
  page : Page,
  cat : String?,
  heat : String?,
) -> Page raise {
  let event = self.event()
  let times = self.timetable()
  let sections = self.heats_sections(event, times)
  let asked = match heat.bind(cast_number) {
    Some(number) =>
      match sections.iter().find_first(s => s.has(number.abs())) {
        Some(s) => Some(s.slug())
        None => cat
      }
    None => cat
  }
  let shown = match
    sections
    .iter()
    .find_first(s => Some(s.slug()) == asked && !s.heats.is_empty()) {
    Some(section) => Some(self.shown_section(event, times, section))
    None => None
  }
  let buttons = self.heats_buttons(event)
  // What's in no category comes last, whatever its number.
  let firsts = sections.filter_map(s => s.heats.get(0).map(slot => slot.number))
  let sorted = firsts.copy()
  sorted.sort()
  let sizes : Map[Int64, Array[Double]] = Map([])
  for slot in slots(self.db, agenda(self.db)) {
    sizes.get_or_init(slot.entries, () => []).push(slot.number)
  }
  let sizes = sizes.iter().to_array()
  sizes.sort_by((a, b) => a.0.compare(b.0))
  let solos = self.db
    .query(
      "SELECT ifnull(h.number, 0) FROM solos s JOIN heats h ON h.id = s.heat_id ORDER BY h.number",
      [],
    )
    .filter_map(r => r[0].real())
  page.showing(
    heats_page(self, page, {
      event,
      times,
      sections,
      asked,
      shown,
      buttons: { ..buttons, renumber: buttons.renumber || firsts != sorted, },
      issues: self.heat_issues(times),
      sizes,
      solos,
      unscheduled: self.db.count(
        "SELECT count(*) FROM heats WHERE number = 0",
        [],
      ),
    }),
  )
}

///|
/// The day and time columns of a section, as text.
fn HeatsPage::when(
  self : HeatsPage,
  site : Site,
  section : HeatsSection,
) -> Array[String] {
  let day = if self.times.oneday { [] } else { [()] }
  let starts = self.times.starts.get(section.key)
  match (starts, self.times.finishes.get(section.key)) {
    (Some(_), Some(_)) if section.key == "Unscheduled" =>
      [..day.map(_ => ""), "", ""]
    (Some(start), Some(finish)) =>
      [
        ..day.map(_ => weekdays[weekday(start / DAY).to_int()]),
        site.clock(start),
        site.clock(finish),
      ]
    _ =>
      match section.item.bind(i => i.day) {
        Some(text) if !@web.is_blank(text) => day.map(_ => text)
        _ => []
      }
  }
}

///|
/// Where a heat is on this page.
fn HeatsPage::heat_link(
  self : HeatsPage,
  site : Site,
  number : Double,
) -> String {
  let at = "heat-\{number_text(number)}"
  match self.sections.rev().iter().find_first(s => s.has(number)) {
    Some(section) => site.section_path(section.slug(), at)
    None => "\{site.heats_path()}#\{at}"
  }
}

///|
/// The heats with this many couples, but for solos.
fn HeatsPage::sized(
  self : HeatsPage,
  size : (Int64, Array[Double]),
) -> Array[Double] {
  if size.0 == 1 {
    size.1.filter(n => !self.solos.contains(n))
  } else {
    size.1
  }
}

///|
fn HeatShown::couples(self : HeatShown) -> Array[Couple] {
  self.floors.iter().flat_map(f => f.1.iter()).to_array()
}

///|
fn HeatShown::id(self : HeatShown) -> String {
  number_text(self.number)
}

///|
/// The dance, if it's the only one.
fn HeatShown::dance(self : HeatShown) -> Int64? {
  let couples = self.couples()
  match couples {
    [first, .. rest] if rest
      .iter()
      .all(c => c.heat.dance_id == first.heat.dance_id) =>
      Some(first.heat.dance_id)
    _ => None
  }
}

///|
/// The rows of a heat: each ballroom's name, a dance's when it isn't in the title, and couples.
priv enum HeatRow {
  Room(String)
  Dances(String)
  Dancing(Couple)
}

///|
fn ShownSection::rows(self : ShownSection, heat : HeatShown) -> Array[HeatRow] {
  let rows = []
  let mut dance = heat.dance().filter(id => !self.divisions.contains(id))
  for floor in heat.floors {
    let (room, couples) = floor
    if couples.is_empty() {
      continue
    }
    if room is Some(room) {
      rows.push(Room(room))
    }
    for c in couples {
      let id = c.heat.dance_id
      if dance != Some(id) {
        let name = match self.divisions.get(id) {
          Some(name) => name
          None => self.dance_name(id)
        }
        rows.push(Dances(name))
        dance = Some(id)
      }
      rows.push(Dancing(c))
    }
  }
  rows
}

///|
fn ShownSection::dance_name(self : ShownSection, id : Int64) -> String {
  self.agenda.dances.get(id).map(d => d.name).unwrap_or("")
}

///|
/// "Closed" or "Open" before a dance's name, unless they're danced together.
fn ShownSection::kind(self : ShownSection, first : Couple) -> String {
  let kind = first.heat.category.unwrap_or("")
  let together = self.event.heat_range_cat == Some(1) &&
    kind is ("Open" | "Closed") &&
    self.agenda.dances.get(first.heat.dance_id) is Some(d) &&
    d.open_category_id == d.closed_category_id
  if together {
    ""
  } else {
    kind
  }
}

///|
/// Who's listed first and second, and which of those in a formation go with the lead (0) and follow (1).
fn ShownSection::partners(
  self : ShownSection,
  c : Couple,
) -> Array[(@rows.Person, Int32)] {
  if self.event.column_order == 1 || is_student(c.lead) {
    [(c.lead, 0), (c.follow, 1)]
  } else {
    [(c.follow, 0), (c.lead, 1)]
  }
}

///|
/// The others in a formation that are listed below a partner. All are, if there's nobody to list them below.
fn Couple::beside(
  self : Couple,
  partner : @rows.Person,
  side : Int32,
) -> Array[@rows.Person] {
  let list = []
  for i, dancer in self.formation {
    if i % 2 == side && (dancer.0.on_floor || partner.id == 0) {
      list.push(dancer.1)
    }
  }
  list
}

///|
/// How often each person is in a heat.
fn HeatShown::tally(self : HeatShown) -> Map[Int64, Int32] {
  let tally = Map([])
  for c in self.couples() {
    if c.number() > 0 {
      for id in [c.entry.lead_id, c.entry.follow_id] {
        tally[id] = tally.get(id).unwrap_or(0) + 1
      }
    }
  }
  tally
}

///|
fn ShownSection::studio(self : ShownSection, c : Couple) -> (Int64, String) {
  let id = match c.entry.studio_id {
    Some(id) => id
    None => c.studio.map(s => s.id).unwrap_or(0)
  }
  (id, self.studios.get(id).unwrap_or(""))
}

///|
fn ShownSection::edit_path(_ : ShownSection, site : Site, c : Couple) -> String {
  if c.solo is Some(_) {
    site.edit_solo_path(c)
  } else {
    "\{site.heats_path()}/\{c.heat.id}/edit"
  }
}
