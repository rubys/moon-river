///|
/// When things happen: seconds since the start of 1970, by the clock where the event is.
type Moment = Int64

///|
const DAY = 86_400L

///|
/// The number of a day such as 2025-03-07, from 1970-01-01.
fn day_number(day : String) -> Int64? {
  guard day.split("-").map(p => @web.cast_int(p.to_owned())).to_array()
    is [Some(y), Some(m), Some(d)] else {
    return None
  }
  // Years that start in March have the odd day last.
  let y = if m < 3 { y - 1 } else { y }
  let m = if m < 3 { m + 9 } else { m - 3 }
  Some(
    365 * y + y / 4 - y / 100 + y / 400 + (153 * m + 2) / 5 + d - 1 - 719_468,
  )
}

///|
/// The day with a number, as 2025-03-07.
fn date_of(number : Int64) -> String {
  let z = number + 719_468
  let era = z / 146_097
  let day = z % 146_097
  let year = (day - day / 1460 + day / 36_524 - day / 146_096) / 365
  let left = day - (365 * year + year / 4 - year / 100)
  let m : Int64 = (5L * left + 2L) / 153L
  let d : Int64 = left - (153L * m + 2) / 5 + 1
  let month : Int64 = if m < 10 { m + 3 } else { m - 9 }
  let year = year + era * 400 + (if month < 3 { 1 } else { 0 })
  let two = (n : Int64) => n.to_string().pad_start(2, '0')
  "\{year}-\{two(month)}-\{two(d)}"
}

///|
let weekdays : Array[String] = [
  "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
]

///|
/// The day of the week of a day's number: 0 is Sunday.
fn weekday(day : Int64) -> Int64 {
  (day % 7 + 11) % 7
}

///|
/// The day of the week a text starts with: Friday, sat, or Friday night.
fn weekday_named(text : String) -> Int64? {
  let text = @web.strip(text).to_lower()
  let word = text.replace_all(old=",", new=" ").split(" ").to_array()[0].to_owned()
  guard word.length() > 2 else { return None }
  weekdays.search_by(d => d.to_lower().has_prefix(word)).map(i => i.to_int64())
}

///|
/// A time of day as people type it, in seconds: 9, 1:30, 10am, 9.30 am, 155pm, 11 a.m. Without am or
/// pm, 1 to 5 are in the afternoon. (`Chronic.parse`)
fn time_of_day(typed : String) -> Int64? {
  let text = @web.strip(typed).to_lower()
  if text == "noon" {
    return Some(43_200)
  }
  let digits = [""]
  let mut half = ""
  for c in text {
    match c {
      '0'..<='9' if half == "" =>
        digits[digits.length() - 1] = "\{digits[digits.length() - 1]}\{c}"
      ':' | '.' if half == "" && digits.length() == 1 => digits.push("")
      '.' | ' ' => ()
      _ => half = "\{half}\{c}"
    }
  }
  let digits = match digits {
    [n] if n.length() is (3 | 4) => {
      let at = n.length() - 2
      [n[:at].to_owned(), n[at:].to_owned()]
    }
    d => d
  }
  guard digits.map(@web.cast_int) is [Some(hour), .. minutes] else {
    return None
  }
  let minute = match minutes {
    [] => 0L
    [Some(n), ..] => n
    [None, ..] => return None
  }
  guard minute < 60 else { return None }
  let hour = match half {
    "" if hour > 0 && hour < 6 && !text.has_prefix("0") => hour + 12
    "" => hour
    "a" | "am" if hour > 0 && hour < 13 => hour % 12
    "p" | "pm" if hour > 0 && hour < 13 => hour % 12 + 12
    _ => return None
  }
  guard hour < 24 else { return None }
  Some(hour * 3600 + minute * 60)
}

///|
/// Whether a time is written as 9:30 or 14:00, which in the agenda means just that.
fn is_clock(text : String) -> Bool {
  match text.split(":").to_array() {
    [h, m] =>
      h.length() is (1 | 2) &&
      m.length() == 2 &&
      h.iter().all(c => c is ('0'..<='9')) &&
      m.iter().all(c => c is ('0'..<='9'))
    _ => false
  }
}

///|
/// The time an agenda item has, in seconds from the start of its day.
fn agenda_time(text : String) -> Int64? {
  if is_clock(text) {
    let (h, m) = @web.cut(text, ":")
    let h = @web.cast_int(h).unwrap_or(0)
    let m = m.bind(@web.cast_int).unwrap_or(0)
    if h < 24 && m < 60 {
      Some(h * 3600 + m * 60)
    } else {
      None
    }
  } else {
    time_of_day(text)
  }
}

///|
/// The moment a day starts, given a date or the name of the first such day after `after`, a day's
/// number. The night of one starts at 8 pm.
fn day_after(text : String, after : Int64) -> Moment? {
  match weekday_named(text) {
    Some(wanted) => {
      let day = after + 1 + (wanted - weekday(after + 1) + 7) % 7
      let night = @web.strip(text).to_lower().has_suffix(" night")
      Some(day * DAY + (if night { 20 * 3600L } else { 0 }))
    }
    None => {
      let day = match half_typed(text) {
        Some(day) => Some(day)
        None => first_day(text)
      }
      day.bind(day_number).map(day => day * DAY)
    }
  }
}

///|
/// How Rails reads a date whose year was left half typed, as 0002-03-21: by the American order, as
/// February 3, 2021. It's wrong, but the times on the agenda only need the same day for all of them.
fn half_typed(date : String) -> String? {
  guard date.has_prefix("000") && date.length() >= 10 else { return None }
  let (month, day, year) = (
    date[2:4].to_owned(),
    date[5:7].to_owned(),
    date[8:10].to_owned(),
  )
  first_day("20\{year}-\{month}-\{day}")
}

///|
/// The number of an event's first day. A date without a year is this year's, or else the next.
fn event_day(date : String, today : String) -> Int64? {
  let known = match half_typed(date) {
    Some(day) => Some(day)
    None => first_day(date)
  }
  match known.bind(day_number) {
    Some(day) => Some(day)
    None => {
      let year = @web.cast_int(today).unwrap_or(0)
      let this = first_day("\{date} \{year}")
      match this {
        Some(day) if weekday_named(date) is None &&
          day[:7].to_owned().lexical_compare(today[:7].to_owned()) < 0 =>
          first_day("\{date} \{year + 1}").bind(day_number)
        day => day.bind(day_number)
      }
    }
  }
}

///|
/// An agenda item: a category, or a later part of one.
priv struct Item {
  category : @rows.Category
  extension : @rows.CatExtension?
  name : String
  order : Int64
  day : String?
  time : String?
  duration : Int64?
}

///|
fn Item::same(self : Item, other : Item) -> Bool {
  self.category.id == other.category.id &&
  self.extension.map(e => e.id) == other.extension.map(e => e.id)
}

///|
/// A heat of the agenda: everyone who's in it.
priv struct Slot {
  number : Double
  /// The first of its heats, by dance, back number and so on.
  first : Placed
  dance : @rows.Dance
  /// How many there are, scratched ones included.
  /// The one that takes longest, if there are several.
  longest : @rows.Dance
  entries : Int64
  /// Whether any isn't scratched.
  on : Bool
}

///|
/// A run of heats that are in the same agenda item, or an item with a length of its own.
priv struct Section {
  key : String
  item : Item?
  heats : Array[Slot]
}

///|
/// The agenda by when things happen (`generate_agenda`). A multi-dance is there once for each of its
/// dances.
priv struct Timetable {
  items : Array[Item]
  sections : Array[Section]
  unscheduled : Array[Slot]
  uncategorized : Array[Slot]
  /// By a section's key, if the event has a date and times.
  starts : Map[String, Moment]
  finishes : Map[String, Moment]
  /// By a heat's number.
  heat_starts : Map[Double, Moment]
  /// Whether anything has a time.
  timed : Bool
  /// Whether anything that's on the agenda would.
  clocked : Bool
  oneday : Bool
}

///|
/// The heats a section has, once each.
fn once(heats : Array[Slot]) -> Array[Slot] {
  let list : Array[Slot] = []
  for slot in heats {
    if !(list.last() is Some(last) && last.number == slot.number) {
      list.push(slot)
    }
  }
  list
}

///|
fn entries_in(heats : Array[Slot]) -> Int64 {
  once(heats).fold(init=0L, (n, slot) => n + slot.entries)
}

///|
/// Every agenda item, as it's stored.
fn Agenda::items(self : Agenda) -> Array[Item] {
  let list : Array[Item] = []
  for _, category in self.categories {
    list.push({
      category,
      extension: None,
      name: category.name,
      order: category.order.unwrap_or(0),
      day: category.day,
      time: category.time,
      duration: category.duration,
    })
  }
  for id, parts in self.parts {
    guard self.categories.get(id) is Some(category) else { continue }
    for part in parts {
      list.push({
        category,
        extension: Some(part),
        name: part_name(category, part),
        order: part.order.unwrap_or(0),
        day: part.day,
        time: part.time,
        duration: part.duration,
      })
    }
  }
  list.sort_by((a, b) => a.order.compare(b.order))
  list
}

///|
/// The last item of each name, in the place of the first.
fn last_named(items : Array[Item]) -> Array[Item] {
  let named : Map[String, Item] = Map([])
  for item in items {
    named[item.name] = item
  }
  named.values().collect()
}

///|
/// The items with the day and time that those without get from the ones before them.
///
/// Of items with one name, the last counts, in the place of the first: times go by name.
fn with_times(all : Array[Item]) -> Array[Item] {
  let items = last_named(all)
  let list : Array[Item] = []
  let mut first_time : String? = None
  for item in items {
    guard list.last() is Some(last) else {
      list.push(item)
      continue
    }
    let day = if blank(item.day) { last.day } else { item.day }
    if day != last.day {
      first_time = None
    }
    let time = if !blank(item.time) {
      if first_time is None {
        first_time = item.time
      }
      item.time
    } else if last.day == day {
      last.time
    } else {
      first_time
    }
    let time = if time is None { last.time } else { time }
    list.push({ ..item, day, time, })
  }
  all.map(item => list.iter().find_first(i => i.same(item)).unwrap_or(item))
}

///|
/// The numbers in `10, 20`.
fn split_sizes(split : String) -> Array[Int64] {
  split
  .replace_all(old=",", new=" ")
  .split(" ")
  .filter(s => s != "")
  .map(s => @web.cast_int(s.to_owned()).unwrap_or(0))
  .to_array()
}

///|
/// How long a dance takes, to compare: how many dances it has, and whether there are semi-finals.
fn dance_time(dance : @rows.Dance) -> (Int64, Bool) {
  (dance.heat_length.unwrap_or(0), dance.semi_finals)
}

///|
/// Every heat there is, by number.
fn slots(db : @db.Db, agenda : Agenda) -> Array[Slot] raise {
  let list : Array[Slot] = []
  for
    r in db.query(
      "SELECT coalesce(h.number, 0), h.category, h.dance_id, \{PRO}, (SELECT category_override_id FROM solos s WHERE s.heat_id = h.id LIMIT 1) FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id ORDER BY abs(coalesce(h.number, 0)), h.dance_id, coalesce(l.back, 0), coalesce(l.type, ''), h.id",
      [],
    ) {
    let number = r[0].real().unwrap_or(0)
    let on = number > 0
    let last = list.length() - 1
    if last >= 0 && list[last].number == number.abs() {
      let slot = list[last]
      // Competitions danced together may not have the same number of dances.
      let longest = match r[2].int().bind(id => agenda.dances.get(id)) {
        Some(dance) if dance_time(dance) > dance_time(slot.longest) => dance
        _ => slot.longest
      }
      list[last] = {
        ..slot,
        longest,
        entries: slot.entries + 1,
        on: slot.on || on,
      }
      continue
    }
    let dance = r[2].int().unwrap_or(0)
    guard agenda.dances.get(dance) is Some(of) else { continue }
    list.push({
      number: number.abs(),
      first: {
        number,
        category: r[1].text().unwrap_or(""),
        dance,
        pro: r[3].bool(),
        own: r[4].int(),
      },
      dance: of,
      longest: of,
      entries: 1,
      on,
    })
  }
  list
}

///|
/// The agenda's items by heat number, and what each has.
fn Site::timetable(self : Site) -> Timetable raise {
  let event = self.event()
  let agenda = agenda(self.db)
  let items = with_times(agenda.items())
  let children = names_by_id(
    self.db,
    "SELECT parent_id, count(*) FROM multis GROUP BY parent_id",
    [],
  )
  let children = id => children.get(id).bind(@web.cast_int).unwrap_or(0)
  // Each heat's item. Those of a category that's split go to its first part that has room.
  let has : Map[String, Array[Slot]] = Map([])
  let unscheduled : Array[Slot] = []
  let uncategorized : Array[Slot] = []
  let put = (item : Item?, slot : Slot) => {
    match item {
      Some(item) => has.get_or_init(item.name, () => []).push(slot)
      None => uncategorized.push(slot)
    }
  }
  let room = (item : Item) => {
    has.get(item.name).map(h => h.length().to_int64()).unwrap_or(0)
  }
  let whole = (id : Int64) => {
    items.iter().find_first(i => i.category.id == id && i.extension is None)
  }
  let mut current = items.get(0)
  // With rooms that rotate, heats are placed a block at a time: until the order of dances starts over.
  let waiting : Array[(Item?, Slot)] = []
  let mut last_order : Int64? = None
  let flush = () => {
    for x in waiting {
      put(x.0, x.1)
    }
    waiting.clear()
  }
  for slot in slots(self.db, agenda) {
    if slot.number == 0 {
      unscheduled.push(slot)
      continue
    }
    let mut item = agenda.place(slot.first).bind(p => whole(p.category))
    let same = match (item, current) {
      (Some(a), Some(b)) => a.same(b)
      (None, None) => true
      _ => false
    }
    if !same &&
      event.heat_range_cat == Some(1) &&
      slot.first.category != "Solo" &&
      slot.dance.open_category_id == slot.dance.closed_category_id &&
      slot.dance.open_category_id ==
      current.bind(c => {
        if c.extension is None {
          Some(c.category.id)
        } else {
          None
        }
      }) {
      item = current
    }
    current = item
    let ballrooms = item
      .bind(i => i.category.ballrooms)
      .unwrap_or(event.ballrooms)
    if item is Some(of) {
      let sizes = split_sizes(of.category.split.unwrap_or(""))
      if sizes is [max, ..] && room(of) >= max {
        ignore(sizes.remove(0))
        let mut max = max
        let parts = items.filter(i => {
          i.extension is Some(_) && i.category.id == of.category.id
        })
        parts.sort_by((a, b) => {
          let part = (i : Item) => i.extension.bind(e => e.part).unwrap_or(0)
          part(a).compare(part(b))
        })
        for part in parts {
          if sizes.is_empty() {
            sizes.push(max)
          }
          max = sizes.remove(0)
          if room(part) < max {
            item = Some(part)
            break
          }
        }
      }
    }
    let times = if slot.first.category == "Multi" {
      @cmp.maximum(children(slot.dance.id), 1)
    } else {
      1
    }
    if ballrooms >= 3 {
      if last_order is Some(last) &&
        slot.dance.order.unwrap_or(0) < last &&
        !waiting.is_empty() {
        flush()
      }
      last_order = slot.dance.order
      for _ in 0..<times.to_int() {
        waiting.push((item, slot))
      }
    } else {
      if !waiting.is_empty() {
        flush()
        last_order = None
      }
      for _ in 0..<times.to_int() {
        put(item, slot)
      }
    }
  }
  flush()
  // By number, a new section each time the item changes.
  let by_name = Map::from_iter(items.iter().map(i => (i.name, i)))
  let all : Array[(String, Slot)] = []
  for name, heats in has {
    for slot in heats {
      all.push((name, slot))
    }
  }
  all.stable_sort_by((a, b) => a.1.number.compare(b.1.number))
  let mut sections : Array[Section] = []
  let seen : Map[String, Int32] = Map([])
  let mut open = ""
  for x in all {
    let (name, slot) = x
    if sections.is_empty() || open != name {
      open = name
      let n = seen.get(name).unwrap_or(0) + 1
      seen[name] = n
      let key = match n {
        1 => name
        2 => "\{name} (continued)"
        n => "\{name} (continued \{n - 1})"
      }
      let item = if n == 1 { by_name.get(name) } else { None }
      sections.push({ key, item, heats: [], })
    }
    sections[sections.length() - 1].heats.push(slot)
  }
  let last = [("Uncategorized", uncategorized), ("Unscheduled", unscheduled)]
  for x in last {
    if !x.1.is_empty() {
      sections.push({ key: x.0, item: None, heats: x.1, })
    }
  }
  sections = with_breaks(sections, items)
  let heat_starts : Map[Double, Moment] = Map([])
  let first = self.first_start(event, items)
  let (starts, finishes) = match first {
    Some(start) => times(event, sections, start, heat_starts)
    None => (Map([]), Map([]))
  }
  let days = Map::from_iter(last_named(items).iter().map(i => (i.day, ()))).length()
  {
    items: agenda.items(),
    sections,
    unscheduled,
    uncategorized,
    starts,
    finishes,
    heat_starts,
    timed: !starts.is_empty() && sections.any(s => !s.heats.is_empty()),
    clocked: first is Some(_),
    oneday: blank(event.date) ||
    (
      event.date.unwrap_or("") is d &&
      d.length() == 10 &&
      first_day(d) == Some(d)
    ) ||
    days <= 1,
  }
}

///|
/// What a section's called, without what makes its key its own.
fn base_name(key : String) -> String {
  match key.find(" (continued") {
    Some(at) if key.has_suffix(")") => key[:at].to_owned()
    _ => key
  }
}

///|
/// Adds the items that have a length and no heats, such as breaks, each before the next item that
/// has a place.
fn with_breaks(
  sections : Array[Section],
  items : Array[Item],
) -> Array[Section] {
  let mut sections = sections
  let named = (key : String) => sections.any(s => s.key == key)
  for item in items.rev() {
    guard item.duration is Some(_) else { continue }
    let mut key = item.name
    if named(key) {
      // Two breaks may have the same name.
      if items
        .filter(i => i.name == item.name && i.duration is Some(_))
        .length() <=
        1 {
        continue
      }
      let mut n = 2
      while named("\{item.name} #\{n}") {
        n += 1
      }
      key = "\{item.name} #\{n}"
    }
    let mut at = sections.length()
    for next in items {
      guard next.order > item.order else { continue }
      let place = sections.search_by(s => {
        match s.item {
          Some(i) if s.heats.is_empty() => i.name == next.name
          _ => base_name(s.key) == next.name
        }
      })
      if place is Some(place) {
        at = place
        break
      }
    }
    let section = { key, item: Some(item), heats: [], }
    sections = [..sections[:at], section, ..sections[at:]]
  }
  sections
}

///|
/// When the event starts, if its agenda has times.
fn Site::first_start(
  self : Site,
  event : @rows.Event,
  items : Array[Item],
) -> Moment? raise {
  guard event.date is Some(date) &&
    !blank(event.date) &&
    event.heat_length is Some(_) &&
    items.any(i => !blank(i.time)) else {
    return None
  }
  // (There's no other clock that the server and the browser both have.)
  let now = self.db
    .value("SELECT datetime('now', 'localtime')", [])
    .text()
    .unwrap_or("1970-01-01 00:00:00")
  let today = now[:10].to_owned()
  let start = match event_day(date, today) {
    Some(day) => day * DAY
    None =>
      day_number(today).unwrap_or(0) * DAY +
      agenda_time(now[11:16].to_owned()).unwrap_or(0)
  }
  let first = items
    .get(0)
    .bind(i => i.day)
    .bind(day => day_after(day, day_number(today).unwrap_or(0)))
  match first {
    Some(at) if at > start && at < start + 3 * DAY => Some(at)
    _ => Some(start)
  }
}

///|
/// When each section starts and finishes, and notes when each heat does. An item's own day and time are the earliest it starts.
fn times(
  event : @rows.Event,
  sections : Array[Section],
  start : Moment,
  heat_starts : Map[Double, Moment],
) -> (Map[String, Moment], Map[String, Moment]) {
  let starts = Map([])
  let finishes = Map([])
  let heat = event.heat_length.unwrap_or(0)
  let solo = event.solo_length.unwrap_or(heat)
  let mut at = start
  for section in sections {
    if section.item is Some(item) {
      if item.day is Some(day) && !@web.is_blank(day) {
        let day = day_after(day, at / DAY - 1)
        if day is Some(day) && day > at && day < at + 3 * DAY {
          at = day
        }
      }
      if item.time is Some(time) && agenda_time(time) is Some(time) {
        at = @cmp.maximum(at, at / DAY * DAY + time)
      }
    }
    starts[section.key] = at
    let began = at
    for slot in once(section.heats) {
      if !heat_starts.contains(slot.number) {
        heat_starts[slot.number] = at
      }
      if slot.longest.heat_length is Some(n) {
        // Semi-finals take as long again.
        let rounds = if slot.longest.semi_finals && slot.entries > 8 {
          2L
        } else {
          1
        }
        at += heat * n * rounds
      } else if slot.on {
        at += if slot.entries == 1 && slot.first.category == "Solo" {
          solo
        } else {
          heat
        }
      }
    }
    if section.item.bind(i => i.duration) is Some(minutes) {
      at = @cmp.maximum(at, began + minutes * 60)
    }
    finishes[section.key] = at
  }
  (starts, finishes)
}

///|
/// 9:30 am, or 09:30 where that's how it's written.
fn Site::clock(self : Site, at : Moment) -> String {
  let minutes = at % DAY / 60
  let (hour, minute) = (minutes / 60, minutes % 60)
  let two = (n : Int64) => n.to_string().pad_start(2, '0')
  if self.locale.has_prefix("en") || self.locale.has_prefix("fr_CA") {
    let half = if hour < 12 { "am" } else { "pm" }
    "\{(hour + 11) % 12 + 1}:\{two(minute)} \{half}"
  } else {
    "\{two(hour)}:\{two(minute)}"
  }
}

///|
/// A row of the agenda page: a run of consecutive heats of an item. One that's interrupted by others
/// has several, counted by `occurrence`; one without heats has one.
priv struct AgendaRow {
  key : String
  name : String
  item : Item
  occurrence : Int32
  heats : Array[Slot]
}

///|
fn AgendaRow::drag_id(self : AgendaRow) -> String {
  let part = self.item.extension.map(e => "-\{part_text(e)}").unwrap_or("")
  let again = if self.occurrence > 0 { ":\{self.occurrence}" } else { "" }
  "\{self.item.category_or_part()}\{part}\{again}"
}

///|
/// The id in its links: a part's own, with which part it is.
fn Item::category_or_part(self : Item) -> Int64 {
  self.extension.map(e => e.id).unwrap_or(self.category.id)
}

///|
/// The rows in the order they happen. An item without heats follows the one before it as stored, so
/// it holds its place until it has some.
fn Timetable::rows(self : Timetable) -> Array[AgendaRow] {
  let rows : Array[AgendaRow] = []
  let counts : Map[String, Int32] = Map([])
  let by_name = Map::from_iter(self.items.iter().map(i => (i.name, i)))
  let of = (item : Item) => {
    "\{item.extension is None}\{item.category_or_part()}"
  }
  for section in self.sections {
    if section.key is ("Unscheduled" | "Uncategorized") {
      continue
    }
    // Breaks know which they are; two may have the same name.
    let item = if section.heats.is_empty() {
      section.item
    } else {
      by_name.get(base_name(section.key))
    }
    guard item is Some(item) else { continue }
    let occurrence = counts.get(of(item)).unwrap_or(0)
    counts[of(item)] = occurrence + 1
    rows.push({
      key: section.key,
      name: if section.heats.is_empty() {
        item.name
      } else {
        section.key
      },
      item,
      occurrence,
      heats: section.heats,
    })
  }
  let mut previous : Item? = None
  for item in self.items {
    if !counts.contains(of(item)) {
      let mut at = 0
      if previous is Some(before) {
        for i, row in rows {
          if row.item.same(before) {
            at = i + 1
          }
        }
      }
      rows.insert(at, {
        key: item.name,
        name: item.name,
        item,
        occurrence: 0,
        heats: [],
      })
    }
    previous = Some(item)
  }
  rows
}
