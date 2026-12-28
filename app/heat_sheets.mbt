// Heat sheets: when everybody dances, and with whom.

///|
/// Every heat, in the order they're danced, with when and where.
priv struct Program {
  event : @rows.Event
  agenda : Agenda
  times : Timetable
  /// Whether times are to be shown, and there are some.
  timed : Bool
  /// By number, then dance and so on, scratched ones and those without a number included.
  heats : Array[Couple]
  floors : Map[Double, Floors[Couple]]
  /// Which ballroom each heat was given, by its id.
  rooms : Map[Int64, String]
}

///|
/// The order of a heat's couples.
fn listed_before(a : Couple, b : Couple) -> Int32 {
  let by_number = a.number().abs().compare(b.number().abs())
  if by_number != 0 {
    return by_number
  }
  let by_dance = a.heat.dance_id.compare(b.heat.dance_id)
  if by_dance != 0 {
    return by_dance
  }
  let by_back = a.lead.back.unwrap_or(0).compare(b.lead.back.unwrap_or(0))
  if by_back != 0 {
    return by_back
  }
  let type_ = (c : Couple) => c.lead.type_.unwrap_or("")
  type_(a).lexical_compare(type_(b))
}

///|
fn Site::program(self : Site) -> Program raise {
  let event = self.event()
  let agenda = agenda(self.db)
  let times = self.timetable()
  let (heats, _) = couples(self.db, "1 = 1", [])
  heats.stable_sort_by(listed_before)
  let wanted = Map::from_iter(
    heats
    .iter()
    .filter(c => c.number() != 0)
    .map(c => (c.number().abs(), ())),
  )
  let floors = if wanted.is_empty() {
    Map([])
  } else {
    self.placed_in(event, agenda, wanted)
  }
  let rooms = Map([])
  for _, floor in floors {
    for x in floor {
      if x.0 is Some(room) {
        for c in x.1 {
          rooms[c.heat.id] = room
        }
      }
    }
  }
  {
    event,
    agenda,
    times,
    timed: event.include_times && times.clocked,
    heats,
    floors,
    rooms,
  }
}

///|
/// When a heat starts, if that's to be shown.
fn Program::start(self : Program, number : Double) -> Moment? {
  if self.timed {
    self.times.heat_starts.get(number.abs())
  } else {
    None
  }
}

///|
/// "L-FB-A1": what a couple's judged as, in little room.
fn Couple::class_text(self : Couple, event : @rows.Event) -> String {
  if self.pro() {
    return "Pro"
  }
  let age = if event.track_ages { " - \{self.age}" } else { "" }
  "\{self.part(event)} - \{self.initials()}\{age}".replace_all(
    old=" - ",
    new="-",
  )
}

///|
/// `Person#join`: "Ann and Bob Smith", or "Ann Jones and Bob Smith".
fn joined(one : @rows.Person, other : @rows.Person) -> String {
  let family = (name : String) => @web.cut(name, ",").0
  let first = if family(one.name) == family(other.name) {
    first_name(one.name)
  } else {
    display_name(one.name)
  }
  "\{first} and \{display_name(other.name)}"
}

///|
/// `Heat#partners`: who else is dancing. A solo may have any number.
fn Couple::others(self : Couple, person : @rows.Person) -> Array[@rows.Person] {
  if !self.is_solo() {
    let other = if self.follow.id == person.id { self.lead } else { self.follow }
    return [other].filter(p => p.id != 0)
  }
  let list : Array[@rows.Person] = []
  for p in [self.lead, self.follow, ..self.formation.map(f => f.1)] {
    if p.id != person.id && p.id != 0 && !list.any(q => q.id == p.id) {
      list.push(p)
    }
  }
  list.stable_sort_by((a, b) => a.name.lexical_compare(b.name))
  list
}

///|
/// What sheets are made from: the program, and what's worked out from it once.
priv struct Sheets {
  site : Site
  program : Program
  /// Whether the heats are on more than one day.
  days : Bool
  /// Those of each heat who have no ballroom, by number.
  unplaced : Map[Double, Array[Int64]]
}

///|
/// Which ballroom, if there's more than one. Solos have the floor to themselves.
fn Sheets::room(self : Sheets, c : Couple) -> String? {
  if c.is_solo() {
    return None
  }
  if self.room_given(c) is Some(room) {
    return Some(room)
  }
  let program = self.program
  let setting = program.agenda
    .place(c.placed())
    .bind(p => program.agenda.categories.get(p.category))
    .bind(category => category.ballrooms)
    .unwrap_or(program.event.ballrooms)
  match setting {
    2 => Some(if is_student(c.lead) { "B" } else { "A" })
    3 => {
      let all = self.unplaced.get(c.number().abs()).unwrap_or([])
      let at = all.search(c.heat.id).unwrap_or(0)
      Some(if at >= all.length() / 2 { "B" } else { "A" })
    }
    4 => c.studio.bind(s => s.ballroom)
    _ => None
  }
}

///|
fn Sheets::room_given(self : Sheets, c : Couple) -> String? {
  match self.program.rooms.get(c.heat.id) {
    Some(room) => Some(room)
    None => c.heat.ballroom.filter(room => !@web.is_blank(room))
  }
}

///|
/// Heats by day, with how many there are of each kind. `who`: those who dance, a line each.
fn Sheets::section(
  self : Sheets,
  title : String?,
  heats : Array[Couple],
  who : (Couple) -> Array[String],
) -> Json {
  let program = self.program
  let days : Array[(Int64?, Array[Json])] = []
  for c in heats {
    let n = c.number()
    let start = program.start(n)
    let day = start.map(at => at / DAY)
    let row : Json = {
      "time": if program.timed {
        let time = start.map(at => self.site.clock(at)).unwrap_or("")
        Json::string(
          time.trim_end(chars="apm").trim_end(chars=" ").to_owned(),
        )
      } else {
        Json::null()
      },
      "number": if n == 0 { "–" } else { number_text(n.abs()) },
      "room": json_text(self.room(c)),
      "dance": program.agenda.dances
      .get(c.heat.dance_id)
      .map(d => d.name)
      .unwrap_or(""),
      "type": json_text(c.heat.category),
      "level": c.class_text(program.event),
      "scratched": n < 0,
      "who": who(c),
    }
    match days.last() {
      Some(last) if last.0 == day => last.1.push(row)
      _ => days.push((day, [row]))
    }
  }
  let count = (kinds : Array[String]) => {
    heats
    .iter()
    .filter(c => {
      c.number() > 0 && kinds.contains(c.heat.category.unwrap_or(""))
    })
    .count()
  }
  let totals = [
    ("Multi", ["Multi"]),
    ("Solo", ["Solo"]),
    ("Freestyle", ["Open", "Closed"]),
  ].filter_map(kind => {
    let n = count(kind.1)
    if n == 0 {
      None
    } else {
      Some(counted(n, kind.0, "\{kind.0}s"))
    }
  })
  {
    "title": json_text(title),
    "days": Json::array(
      days.map(day => {
        let shown : Json = {
          "day": json_text(
            day.0
            .filter(_ => self.days)
            .map(n => self.site.long_date(date_of(n))),
          ),
          "rows": Json::array(day.1),
        }
        shown
      }),
    ),
    "totals": totals.join(", "),
  }
}

///|
/// How many heats, for each time they're listed, the print server makes a PDF of at a time. Typst needs
/// about 80 KB for each.
const HEATS_IN_PART = 4000

///|
/// Sheets for these people, and then for the studios with these ids.
fn Site::heat_sheets(
  self : Site,
  papersize : String?,
  people : Array[@rows.Person],
  studios : Array[Named],
) -> Answer raise {
  let program = self.program()
  let on = Map([])
  if program.timed {
    for _, at in program.times.heat_starts {
      on[at / DAY] = ()
    }
  }
  let sheets : Sheets = {
    site: self,
    program,
    days: on.length() > 1,
    unplaced: Map([]),
  }
  let dancing : Map[Int64, Array[Couple]] = Map([])
  let taught : Map[Int64, Array[Couple]] = Map([])
  let by_studio : Map[Int64, Array[Couple]] = Map([])
  for c in program.heats {
    if sheets.room_given(c) is None {
      sheets.unplaced
      .get_or_init(c.number().abs(), () => [])
      .push(c.heat.id)
    }
    let who = [c.lead.id, c.follow.id]
    for f in c.formation {
      if f.0.on_floor {
        who.push(f.1.id)
      }
    }
    for i, id in who {
      if !who[:i].contains(id) {
        dancing.get_or_init(id, () => []).push(c)
      }
    }
    if c.entry.instructor_id is Some(id) && (c.lead.id != 0 || c.follow.id != 0) {
      taught.get_or_init(id, () => []).push(c)
    }
    if c.subject.studio_id is Some(id) {
      by_studio.get_or_init(id, () => []).push(c)
    }
  }
  let names = names_by_id(self.db, "SELECT id, name FROM studios", [])
  let list : Array[Json] = []
  let mut rows = 0
  for person in people {
    guard dancing.get(person.id) is Some(heats) else { continue }
    rows += heats.length()
    let sections = [
      sheets.section(None, heats, c => {
        c.others(person).map(p => display_name(p.name))
      }),
    ]
    if is_professional(person) && taught.get(person.id) is Some(couples) {
      rows += couples.length()
      sections.push(
        sheets.section(Some("Couples"), couples, c => [
          joined(c.follow, c.lead),
        ]),
      )
    }
    list.push({
      "name": person.name,
      "back": json_text(person.back.map(n => n.to_string())),
      "studio": json_text(person.studio_id.bind(id => names.get(id))),
      "kind": "person",
      "sections": Json::array(sections),
    })
  }
  if program.event.print_studio_heats {
    for studio in studios {
      guard by_studio.get(studio.id) is Some(heats) else { continue }
      rows += heats.length()
      let section = sheets.section(None, heats, c => [
        display_name(c.lead.name),
        display_name(c.follow.name),
      ])
      list.push({
        "name": studio.name,
        "back": Json::null(),
        "studio": Json::null(),
        "kind": "studio",
        "sections": Json::array([section]),
      })
    }
  }
  self.print("heat-sheets", papersize, {
    "sheets": Json::array(list),
    "times": Json::boolean(program.timed),
    "parts": json_int(
      Some(
        if rows > HEATS_IN_PART {
          ((rows + HEATS_IN_PART - 1) / HEATS_IN_PART).to_int64()
        } else {
          1
        },
      ),
    ),
  })
}

///|
/// Everybody's.
fn Site::all_heat_sheets(self : Site, papersize : String?) -> Answer raise {
  let people = @rows.select(
    self.db,
    "WHERE type IN ('Student', 'Professional') ORDER BY name COLLATE NOCASE",
    [],
  )
  let studios = if people.length() == 1 {
    []
  } else {
    named(
      self.db.query(
        "SELECT id, name FROM studios WHERE name <> 'Event Staff' ORDER BY name",
        [],
      ),
    )
  }
  self.heat_sheets(papersize, people, studios)
}

///|
fn Site::person_heat_sheet(
  self : Site,
  papersize : String?,
  id : Int64,
) -> Answer raise {
  self.heat_sheets(papersize, [find(self.db, id)], [])
}

///|
fn Site::studio_heat_sheets(
  self : Site,
  papersize : String?,
  id : Int64,
) -> Answer raise {
  let studio : @rows.Studio = find(self.db, id)
  let people = @rows.select(
    self.db,
    "WHERE type IN ('Student', 'Professional') AND studio_id = ? ORDER BY name",
    [Integer(id)],
  )
  self.heat_sheets(papersize, people, [{ id, name: studio.name, }])
}
