// Heat books: the whole event in order, for those who run it, its judges and its emcee.

///|
priv struct Book {
  site : Site
  program : Program
  /// `master`, `judge` or `emcee`.
  kind : String
  /// Whose book it is, if it's one judge's.
  judge : @rows.Person?
  /// Which solos that judge has: `none`, `even`, `odd`, or else all.
  solos : String?
  /// Who scores a heat, by its id.
  assigned : Map[Int64, String]
  /// What the parts of a competition are called, by its dance.
  divisions : Map[Int64, String]
  /// The dances of a multi-dance, by its own dance.
  parts : Map[Int64, Array[String]]
  studios : Map[Int64, String]
  /// Those who teach a couple that they aren't in, by id.
  instructors : Map[Int64, String]
  /// Who was in the heat before, and who's in this one.
  mut before : Map[Int64, Unit]
  mut now : Map[Int64, Unit]
}

///|
/// The lines of a heat that don't depend on which ballroom.
fn Book::dance_name(self : Book, id : Int64) -> String {
  self.program.agenda.dances.get(id).map(d => d.name).unwrap_or("")
}

///|
/// The dances that a heat's danced as: none but for multi-dances.
fn Book::danced_as(self : Book, first : Couple) -> Array[String] {
  if first.heat.category == Some("Multi") && first.number() != 0 {
    self.parts.get(first.heat.dance_id).unwrap_or([])
  } else {
    []
  }
}

///|
/// " / Tango", for a solo of two dances.
fn Book::combo(self : Book, c : Couple) -> String {
  match c.solo.bind(s => s.combo_dance_id) {
    Some(id) if c.is_solo() => " / \{self.dance_name(id)}"
    _ => ""
  }
}

///|
/// A judge's own book has only the couples they're to score.
fn Book::to_score(self : Book, couples : Array[Couple]) -> Array[Couple] {
  match (self.judge, couples) {
    (Some(judge), [first, ..]) if first.heat.category is Some("Open" | "Closed") => {
      let name = display_name(judge.name)
      couples.filter(c => self.assigned.get(c.heat.id) == Some(name))
    }
    _ => couples
  }
}

///|
fn Book::title(
  self : Book,
  section : String,
  number : Double,
  first : Couple,
  everyone : Array[Couple],
) -> String {
  let agenda = self.program.agenda
  let kind = first.heat.category.unwrap_or("")
  let together = self.program.event.heat_range_cat == Some(1) &&
    kind is ("Open" | "Closed") &&
    agenda.dances.get(first.heat.dance_id) is Some(d) &&
    d.open_category_id == d.closed_category_id
  let parts = self.danced_as(self.first_in(number, everyone[0]))
  let last = everyone[everyone.length() - 1]
  let one = everyone[0].heat.dance_id
  let name = if one == last.heat.dance_id &&
    // (As in showcase, one that ends with the dance it starts with counts as that dance.)
    parts.get(0) == parts.last() &&
    !self.divisions.contains(one) {
    let part = match parts {
      [part, ..] => " - \{part}"
      [] => ""
    }
    "\{self.dance_name(first.heat.dance_id)}\{part}\{self.combo(first)}"
  } else {
    section
  }
  if together {
    name
  } else {
    "\{kind} \{name}"
  }
}

///|
fn Book::people(self : Book, people : Array[@rows.Person]) -> Json {
  Json::array(
    people
    .filter(p => p.id != 0)
    .map(p => {
      self.now[p.id] = ()
      let shown : Json = {
        "name": display_name(p.name),
        "again": self.kind == "emcee" && self.before.contains(p.id),
      }
      shown
    }),
  )
}

///|
fn Book::row(self : Book, c : Couple, number : Double) -> Json {
  let event = self.program.event
  let (one, two) = if event.column_order == 1 || is_student(c.lead) {
    (c.lead, c.follow)
  } else {
    (c.follow, c.lead)
  }
  let beside = (side : Int32) => {
    let list = []
    for i, dancer in c.formation {
      if i % 2 == side && dancer.0.on_floor {
        list.push(dancer.1)
      }
    }
    list
  }
  let studio = match c.entry.studio_id {
    Some(id) => Some(id)
    None => c.subject.studio_id
  }
  let ones = self.people([one, ..beside(0)])
  let twos = self.people([two, ..beside(1)])
  {
    "dance": if number == 0 {
      Json::string(
        "\{c.heat.category.unwrap_or("")} \{self.dance_name(c.heat.dance_id)}\{self.combo(c)}",
      )
    } else {
      Json::null()
    },
    "back": json_text(
      if c.is_solo() {
        None
      } else {
        c.lead.back.map(n => n.to_string())
      },
    ),
    "one": ones,
    "two": twos,
    "level": if self.kind == "master" {
      c.level_name()
    } else {
      c.class_text(event)
    },
    "studio": json_text(studio.bind(id => self.studios.get(id))),
    "scratched": c.number() < 0,
    "judge": if self.kind == "judge" && self.judge is None {
      let name = self.assigned.get(c.heat.id).unwrap_or("")
      Json::string(
        String::from_iter(name.iter().filter(c => c is ('A'..<='Z'))),
      )
    } else {
      Json::null()
    },
  }
}

///|
/// Those in one ballroom. When competitions are danced together, by competition.
fn Book::groups(self : Book, couples : Array[Couple], number : Double) -> Json {
  let first = couples[0].heat.dance_id
  let same = first == couples[couples.length() - 1].heat.dance_id &&
    !self.divisions.contains(first)
  let groups : Array[(Int64, Array[Couple])] = []
  for c in couples {
    match groups.last() {
      Some(last) if last.0 == c.heat.dance_id => last.1.push(c)
      _ => groups.push((c.heat.dance_id, [c]))
    }
  }
  let list = []
  for i, group in groups {
    let (dance, couples) = group
    let name = if same && i == 0 {
      None
    } else if self.divisions.get(dance) is Some(name) {
      Some(name)
    } else {
      Some(
        match self.danced_as(self.first_in(number, couples[0])) {
          [part, ..] => "\{self.dance_name(dance)} - \{part}"
          [] => self.dance_name(dance)
        },
      )
    }
    let shown : Json = {
      "name": json_text(name),
      "rows": Json::array(couples.map(c => self.row(c, number))),
    }
    list.push(shown)
  }
  Json::array(list)
}

///|
/// The first of a heat's couples, by which it's in the agenda.
fn Book::first_in(self : Book, number : Double, other : Couple) -> Couple {
  match self.program.heats.search_by(c => c.number().abs() == number) {
    Some(at) => self.program.heats[at]
    None => other
  }
}

///|
/// What's at the top of the form for scoring a solo.
fn Book::solo(self : Book, c : Couple) -> Json {
  let pair = if self.program.event.column_order == 1 ||
    is_professional(c.follow) {
    [c.lead, c.follow]
  } else {
    [c.follow, c.lead]
  }
  let studio = pair[0].studio_id.bind(id => self.studios.get(id))
  let dancers = [..pair, ..c.formation.filter(f => f.0.on_floor).map(f => f.1)]
  let names = if dancers is [one, two] {
    joined(one, two)
  } else {
    let names = dancers.map(p => display_name(p.name))
    let last = names.length() - 1
    "\{names[:last].to_owned().join(", ")}, and \{names[last]}"
  }
  let teacher = match c.entry.instructor_id {
    Some(id) => self.instructors.get(id)
    None =>
      Some(
        if c.follow.id == c.subject.id {
          c.lead.name
        } else {
          c.follow.name
        },
      )
  }
  {
    "dance": "\{self.dance_name(c.heat.dance_id)}\{self.combo(c)}",
    "level": c.level_name(),
    "studio": json_text(studio),
    "names": names,
    "student": if c.entry.instructor_id is Some(_) {
      joined(c.lead, c.follow)
    } else {
      display_name(c.subject.name)
    },
    "student_studio": json_text(
      c.subject.studio_id.bind(id => self.studios.get(id)),
    ),
    "teacher": json_text(teacher.map(display_name)),
  }
}

///|
/// A heat, unless there's nothing in it for this judge.
fn Book::heat(self : Book, section : String, number : Double) -> Json? {
  let floors = if number == 0 {
    [(None, self.program.heats.filter(c => c.number() == 0))]
  } else {
    self.program.floors.get(number).unwrap_or([])
  }
  let everyone = floors.iter().flat_map(f => f.1.iter()).to_array()
  let floors = floors
    .map(f => (f.0, self.to_score(f.1)))
    .filter(f => !f.1.is_empty())
  let couples = floors.iter().flat_map(f => f.1.iter()).to_array()
  guard couples is [first, ..] else { return None }
  if self.kind == "judge" && first.is_solo() {
    if !reviews(self.solos.unwrap_or("all"), number) {
      return None
    }
    return Some({ "number": number_text(number), "solo": self.solo(first) })
  }
  // Who was in the heat before is of use to an emcee.
  if number > 0 {
    self.before = self.now
    self.now = Map([])
  }
  let program = self.program
  Some({
    "number": number_text(number),
    "title": json_text(
      if number > 0 {
        Some(self.title(section, number, first, everyone))
      } else {
        None
      },
    ),
    "time": json_text(
      if number > 0 {
        program.start(number).map(at => self.site.clock(at))
      } else {
        None
      },
    ),
    "count": counted(couples.length(), "entry", "entries"),
    "scratched": couples.all(c => c.number() < 0),
    "scoring": json_text(
      if self.kind == "judge" {
        Some(scoring_for(program.event, first.heat.category.unwrap_or("")))
      } else {
        None
      },
    ),
    "rooms": Json::array(
      floors.map(f => {
        let room : Json = {
          "room": json_text(f.0),
          "groups": self.groups(f.1, number),
        }
        room
      }),
    ),
  })
}

///|
/// The agenda, for the first page.
fn Book::overview(self : Book, sections : Array[HeatsSection]) -> Json {
  let times = self.program.times
  Json::array(
    sections.map(s => {
      let scheduled = s.key != "Unscheduled"
      let starts = if scheduled && self.program.timed {
        times.starts.get(s.key)
      } else {
        None
      }
      let day = if times.oneday {
        None
      } else {
        match starts {
          Some(at) => Some(weekdays[weekday(at / DAY).to_int()])
          None => s.item.bind(i => i.day).filter(day => !@web.is_blank(day))
        }
      }
      let number = (slot : Slot?) => {
        json_text(
          if scheduled {
            Some(slot.map(slot => number_text(slot.number)).unwrap_or(""))
          } else {
            None
          },
        )
      }
      let clock = (at : Moment?) => json_text(at.map(at => self.site.clock(at)))
      let shown : Json = {
        "id": s.key,
        "name": s.name,
        "day": json_text(day),
        "first": number(s.heats.get(0)),
        "last": number(s.heats.last()),
        "start": clock(starts),
        "finish": clock(starts.bind(_ => times.finishes.get(s.key))),
      }
      shown
    }),
  )
}

///|
/// `kind`: `judge` or `emcee`; anything else is the master book.
fn Site::heat_book(
  self : Site,
  papersize : String?,
  kind : String?,
  judge : String?,
  solos : String?,
) -> Answer raise {
  let program = self.program()
  let event = program.event
  let kind = match kind {
    Some("judge" | "emcee" as kind) => kind
    _ => "master"
  }
  let judge : @rows.Person? = match judge {
    Some(id) if kind == "judge" => Some(find(self.db, id_of(id)))
    _ => None
  }
  let assigned = Map([])
  if kind == "judge" {
    for
      r in self.db.query(
        "SELECT s.heat_id, p.name FROM scores s JOIN people p ON p.id = s.judge_id ORDER BY s.id",
        [],
      ) {
      if r is [Integer(heat), Text(name), ..] {
        assigned[heat] = display_name(name)
      }
    }
  }
  let solos = match (solos, judge) {
    (Some(_), _) => solos
    (None, Some(judge)) => {
      let settings : @rows.Judge? = @rows.first(
        self.db,
        "WHERE person_id = ? ORDER BY id",
        [Integer(judge.id)],
      )
      settings.map(s => downcase(s.review_solos))
    }
    _ => None
  }
  let parts : Map[Int64, Array[String]] = Map([])
  for
    r in self.db.query(
      "SELECT m.parent_id, d.name FROM multis m JOIN dances d ON d.id = m.dance_id ORDER BY m.parent_id, coalesce(m.slot, m.id), m.id",
      [],
    ) {
    if r is [Integer(id), Text(name), ..] {
      parts.get_or_init(id, () => []).push(name)
    }
  }
  let book : Book = {
    site: self,
    program,
    kind,
    judge,
    solos,
    assigned,
    divisions: names_by_id(
      self.db,
      "SELECT dance_id, name FROM multi_levels ORDER BY id DESC",
      [],
    ),
    parts,
    studios: names_by_id(self.db, "SELECT id, name FROM studios", []),
    instructors: names_by_id(
      self.db,
      "SELECT id, name FROM people WHERE id IN (SELECT instructor_id FROM entries)",
      [],
    ),
    before: Map([]),
    now: Map([]),
  }
  let sections = self.heats_sections(event, program.times)
  let categories = []
  for s in sections {
    let heats = once(s.heats).filter_map(slot => book.heat(s.name, slot.number))
    if !heats.is_empty() {
      let shown : Json = {
        "id": s.key,
        "name": s.name,
        "heats": Json::array(heats),
      }
      categories.push(shown)
    }
  }
  let theme = event.theme.unwrap_or(event.location.unwrap_or(""))
  self.print(
    "heat-book",
    papersize,
    {
      "kind": Json::string(kind),
      "judge": json_text(judge.map(p => display_name(p.name))),
      "theme": Json::array(lines_of(theme).map(line => Json::string(line))),
      "comments": Json::boolean(event.judge_comments),
      "solo_scoring": Json::string(event.solo_scoring),
      "agenda": book.overview(sections),
      "categories": Json::array(categories),
    },
    images=["arthur-murray-logo-wide.png"],
    font=event.font_family,
  )
}
