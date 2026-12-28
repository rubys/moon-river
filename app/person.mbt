///|
/// A person's own page.
priv struct PersonPage {
  person : @rows.Person
  event : @rows.Event
  /// Everyone, by id.
  people : Map[Int64, @rows.Person]
  studios : Map[Int64, String]
  level : String
  age : @rows.Age?
  /// Those whose invoices they're sent.
  responsible : Array[@rows.Person]
  /// Their entries, by who they dance with.
  entries : Array[(@rows.Person, Array[EntryRow])]
  dances : Array[DanceRow]
  heats : Array[Couple]
  solos : Array[Couple]
  agenda : Agenda
  /// The marks they've been given, by dance, and the categories they were scored in as a whole.
  scores : Map[Int64, Map[(String, String), Int64]]
  categories : Array[String]
  columns : Array[ScoreColumn]
  summary : Array[(String, Map[String, Int64])]
  /// Whether this event has heats to add them to, and routines.
  adds_heats : Bool
  routines : Bool
  judge : JudgeSection?
  /// Whether there's anyone else to announce heats, or to play the music.
  no_emcee : Bool
  no_dj : Bool
  /// Where a student's recordings are, if judges make any.
  recordings : String?
}

///|
/// An entry as its row shows it: how many heats and solos, and why it's marked if it is.
priv struct EntryRow {
  entry : @rows.Entry
  heats : Int32
  solos : Int32
  instructor : @rows.Person?
  level : String
  age : String
  invoice : String
  strict : Bool
}

///|
/// How often they do a dance with each partner.
priv struct DanceRow {
  id : Int64
  name : String
  counts : Array[Int32]
}

///|
/// A column of marks: one mark in one kind of heat. Closed heats' are shaded.
priv struct ScoreColumn {
  category : String
  mark : String
}

///|
/// What a judge's page has besides.
priv struct JudgeSection {
  settings : @rows.Judge
  /// Whether judges are assigned couples, and whether that's still allowed.
  assigned : Bool
  closed : Bool
  /// The ballrooms to choose from, if there are several.
  ballrooms : Array[(String, String)]
  /// Who they are as a dancer.
  dancer : Int64?
  /// Whether scoring needs more than a card for each couple.
  detailed : Bool
  multis : Bool
}

///|
fn sum(numbers : Array[Int32]) -> Int32 {
  numbers.iter().fold(init=0, (a, b) => a + b)
}

///|
/// Whether a heat hasn't been scratched.
fn Couple::active(self : Couple) -> Bool {
  self.number() >= 0
}

///|
fn Couple::is_solo(self : Couple) -> Bool {
  self.heat.category == Some("Solo")
}

///|
/// `Entry#pro`, for an entry that someone is the lead or follow of.
fn professionals_only(lead : @rows.Person, follow : @rows.Person) -> Bool {
  let subject = if is_professional(lead) || lead.id == 0 {
    follow
  } else {
    lead
  }
  !is_student(subject)
}

///|
/// `Entry#invoice_studio`: the studio that's billed, or Split.
fn invoice_studio(
  entry : @rows.Entry,
  lead : @rows.Person,
  follow : @rows.Person,
  instructor : @rows.Person?,
  event : @rows.Event,
) -> Int64? {
  let by_student = event.proam_studio_invoice == "A"
  let split = lead.studio_id != follow.studio_id
  match (entry.studio_id, instructor) {
    (Some(studio), _) => Some(studio)
    (None, Some(instructor)) => instructor.studio_id
    _ if is_professional(lead) =>
      if is_professional(follow) && split {
        None
      } else if by_student {
        follow.studio_id
      } else {
        lead.studio_id
      }
    _ if is_professional(follow) =>
      if by_student {
        lead.studio_id
      } else {
        follow.studio_id
      }
    _ => if split { None } else { lead.studio_id }
  }
}

///|
/// Everyone they dance with, by first name, and their entries together.
fn Site::entries_with(
  self : Site,
  person : @rows.Person,
  event : @rows.Event,
  people : Map[Int64, @rows.Person],
  studios : Map[Int64, String],
  heats : Array[Couple],
) -> Array[(@rows.Person, Array[EntryRow])] raise {
  let entries : Array[@rows.Entry] = @rows.select(
    self.db,
    "WHERE lead_id = ?1 OR follow_id = ?1 ORDER BY lead_id <> ?1, id",
    [Integer(person.id)],
  )
  let levels = names_by_id(self.db, "SELECT id, name FROM levels", [])
  let ages = names_by_id(self.db, "SELECT id, category FROM ages", [])
  let rows : Map[Int64, Array[EntryRow]] = Map([])
  for entry in entries {
    guard people.get(entry.lead_id) is Some(lead) &&
      people.get(entry.follow_id) is Some(follow) else {
      continue
    }
    let partner = if lead.id == person.id { follow } else { lead }
    let active = heats.filter(c => c.entry.id == entry.id && c.active())
    let solos = active.filter(c => c.is_solo() && c.solo is Some(_)).length()
    let instructor = entry.instructor_id.bind(id => people.get(id))
    let pro = professionals_only(lead, follow)
    let ageless = pro || lead.id == 0
    rows
    .get_or_init(partner.id, () => [])
    .push({
      entry,
      heats: active.length() - solos,
      solos,
      instructor,
      level: if pro {
        "Professional"
      } else if lead.id == 0 {
        "Studio Formation"
      } else {
        levels.get(entry.level_id).unwrap_or("")
      },
      age: if ageless {
        "-"
      } else {
        ages.get(entry.age_id).unwrap_or("")
      },
      invoice: match invoice_studio(entry, lead, follow, instructor, event) {
        Some(studio) => studios.get(studio).unwrap_or("")
        None => "Split"
      },
      strict: event.strict_scoring &&
      (
        Some(entry.level_id) != person.level_id ||
        (event.track_ages && Some(entry.age_id) != person.age_id)
      ),
    })
  }
  // Those who follow them first, for partners with the same first name.
  let partners = [
    ..entries.map(e => e.follow_id),
    ..entries.map(e => e.lead_id),
  ]
  let seen = Map([])
  let list = []
  for id in partners {
    if id != person.id && !seen.contains(id) {
      seen[id] = ()
      if (people.get(id), rows.get(id)) is (Some(partner), Some(rows)) {
        list.push((partner, rows))
      }
    }
  }
  list.stable_sort_by((a, b) => {
    first_name(a.0.name).lexical_compare(first_name(b.0.name))
  })
  list
}

///|
fn first_name(name : String) -> String {
  names_of(name).last().unwrap_or("")
}

///|
/// The columns of marks (`ScoreTabulator`): closed heats' and then open ones', or one set if
/// they're scored alike. Numbers have a column for each that was given.
fn score_columns(
  event : @rows.Event,
  scores : Map[Int64, Map[(String, String), Int64]],
) -> Array[ScoreColumn] {
  let together = event.closed_scoring == "=" ||
    event.heat_range_cat.unwrap_or(0) > 0
  let categories = if together { ["Open"] } else { ["Closed", "Open"] }
  let columns = []
  for category in categories {
    let marks = match scoring_for(event, category) {
      "1" => ["1", "2", "3", "F"]
      "G" => ["GH", "G", "S", "B"]
      "&" => ["5", "4", "3", "2", "1"]
      "#" => {
        let given : Map[String, Unit] = Map([])
        for marks in scores.values() {
          for key in marks.keys() {
            if key.0 == category {
              given[key.1] = ()
            }
          }
        }
        let list = given.keys().to_array()
        list.sort_by((a, b) => a.lexical_compare(b))
        list
      }
      _ => []
    }
    for mark in marks {
      columns.push({ category, mark, })
    }
  }
  columns
}

///|
/// What a judge's page has to set and to open.
fn Site::judge_section(
  self : Site,
  person : @rows.Person,
  event : @rows.Event,
) -> JudgeSection raise {
  let several = event.ballrooms > 1 ||
    self.db.count("SELECT coalesce(max(ballrooms), 0) FROM categories", []) > 1
  {
    settings: judge_settings(self.db, person.id),
    assigned: event.assign_judges > 0 &&
    self.db.count("SELECT count(*) FROM people WHERE type = 'Judge'", []) > 1,
    // As in showcase, this one event's assignments are final.
    closed: self.name == "2025-coquitlam-showcase",
    ballrooms: if several {
      let rooms = self.ballroom_options(event)
      [("Both", if rooms.length() > 2 { "All" } else { "Both" }), ..rooms]
    } else {
      []
    },
    dancer: self.db
    .value(
      "SELECT id FROM people WHERE name = ? AND type = 'Professional' LIMIT 1",
      [Text(person.name)],
    )
    .int(),
    detailed: event.judge_comments ||
    ["Open", "Closed"]
    .iter()
    .any(c => scoring_for(event, c) is ("#" | "+" | "&" | "@")),
    multis: self.db.count(
      "SELECT count(*) FROM dances WHERE multi_category_id IS NOT NULL",
      [],
    ) >
    0,
  }
}

///|
fn Site::person_show(self : Site, page : Page, id : Int64) -> Page raise {
  let person : @rows.Person = find(self.db, id)
  let event = self.event()
  let people : Array[@rows.Person] = @rows.select(self.db, "", [])
  let responsible = people.filter(p => p.invoice_to_id == Some(id))
  responsible.stable_sort_by((a, b) => a.name.lexical_compare(b.name))
  let people = by(people, p => p.id)
  let studios = names_by_id(self.db, "SELECT id, name FROM studios", [])
  let (heats, _) = couples(
    self.db,
    "entry_id IN (SELECT id FROM entries WHERE lead_id = \{id} OR follow_id = \{id}) OR id IN (SELECT s.heat_id FROM formations f JOIN solos s ON s.id = f.solo_id WHERE f.person_id = \{id} AND f.on_floor)",
    [],
  )
  heats.stable_sort_by((a, b) => a.number().abs().compare(b.number().abs()))
  let solos = heats.filter(c => c.is_solo() && c.solo is Some(_))
  let solo_id = (c : Couple) => c.solo.map(s => s.id).unwrap_or(0)
  solos.stable_sort_by((a, b) => solo_id(a).compare(solo_id(b)))
  let entries = self.entries_with(person, event, people, studios, heats)
  let dances : Array[@rows.Dance] = @rows.select(
    self.db,
    "ORDER BY \"order\"",
    [],
  )
  let floor = heats.filter(c => c.active() && !c.is_solo())
  let dances : Array[DanceRow] = dances
    .map(d => {
      let danced = floor.filter(c => c.heat.dance_id == d.id)
      {
        id: d.id,
        name: d.name,
        counts: entries.map(e => {
          danced
          .filter(c => c.lead.id == e.0.id || c.follow.id == e.0.id)
          .length()
        }),
      }
    })
    .filter(d => d.counts.iter().any(n => n > 0))
  let scores : Map[Int64, Map[(String, String), Int64]] = Map([])
  for
    r in self.db.query(
      "SELECT h.dance_id, h.category, s.value, count(s.value) FROM scores s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id WHERE e.lead_id = ?1 OR e.follow_id = ?1 GROUP BY 1, 2, 3",
      [Integer(id)],
    ) {
    if r is [Integer(dance), category, value, Integer(n)] {
      let marks = scores.get_or_init(dance, () => Map([]))
      if value is Text(value) {
        marks[(category.text().unwrap_or(""), value)] = n
      }
    }
  }
  let summary : Map[Int64, (String, Map[String, Int64])] = Map([])
  if is_student(person) {
    for
      r in self.db.query(
        "SELECT d.id, d.name, s.value, count(*) FROM scores s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id JOIN dances d ON d.id = h.dance_id WHERE (e.lead_id = ?1 OR e.follow_id = ?1) AND h.number >= 1 AND s.value <> '' GROUP BY d.id, s.value ORDER BY d.\"order\", d.id",
        [Integer(id)],
      ) {
      if r is [Integer(dance), Text(name), Text(value), Integer(n)] {
        summary.get_or_init(dance, () => (name, Map([]))).1[value] = n
      }
    }
  }
  let any = sql => self.db.count("SELECT EXISTS (\{sql})", []) > 0
  page.showing(
    person_show(self, page, {
      person,
      event,
      people,
      studios,
      level: match person.level_id {
        Some(level) =>
          self.db
          .value("SELECT name FROM levels WHERE id = ?", [Integer(level)])
          .text()
          .unwrap_or("")
        None => ""
      },
      age: match person.age_id {
        Some(age) => @rows.by_id(self.db, age)
        None => None
      },
      responsible,
      entries,
      dances,
      heats,
      solos,
      agenda: agenda(self.db),
      scores,
      categories: self.db
      .query(
        "SELECT name FROM categories WHERE id IN (SELECT -heat_id FROM scores WHERE person_id = ? AND heat_id < 0 AND good <> '') ORDER BY id",
        [Integer(id)],
      )
      .map(r => r[0].text().unwrap_or("")),
      columns: score_columns(event, scores),
      summary: summary.values().to_array(),
      adds_heats: event.include_open ||
      event.include_closed ||
      any("SELECT 1 FROM dances WHERE heat_length IS NOT NULL"),
      routines: !event.agenda_based_entries &&
      any("SELECT 1 FROM categories WHERE routines"),
      judge: if person.type_ == Some("Judge") {
        Some(self.judge_section(person, event))
      } else {
        None
      },
      no_emcee: !any("SELECT 1 FROM people WHERE type = 'Emcee'"),
      no_dj: !any("SELECT 1 FROM people WHERE type = 'DJ'"),
      recordings: if event.judge_recordings &&
        is_student(person) &&
        person.invoice_to_id is None {
        self.student_recordings_path(id)
      } else {
        None
      },
    }),
  )
}

///|
fn PersonPage::kind(self : PersonPage) -> String {
  self.person.type_.unwrap_or("")
}

///|
/// Whether they dance, and so have entries, heats and an invoice.
fn PersonPage::dances_here(self : PersonPage) -> Bool {
  is_student(self.person) || is_professional(self.person)
}

///|
fn PersonPage::busy(self : PersonPage) -> Bool {
  !(self.heats.is_empty() && self.solos.is_empty())
}

///|
fn PersonPage::scored(self : PersonPage) -> Bool {
  !(self.scores.is_empty() && self.categories.is_empty())
}

///|
/// Whether some of their entries are billed to one studio and some to another.
fn PersonPage::billed_apart(self : PersonPage) -> Bool {
  let studios : Map[String, Unit] = Map([])
  for e in self.entries {
    for row in e.1 {
      studios[row.invoice] = ()
    }
  }
  self.event.heat_cost is Some({ cents, }) && cents > 0 && studios.length() > 1
}

///|
fn PersonPage::instructed(self : PersonPage) -> Bool {
  self.entries.iter().any(e => e.1.iter().any(row => row.instructor is Some(_)))
}

///|
/// Whether to say how to score by card and by table: only when a mark is all that's asked for.
fn PersonPage::two_ways(self : PersonPage) -> Bool {
  self.judge is Some({ detailed: false, .. })
}

///|
/// Whether this is who announces heats: an emcee, or without one, the DJ.
fn PersonPage::announces(self : PersonPage) -> Bool {
  self.kind() == "Emcee" || (self.kind() == "DJ" && self.no_emcee)
}

///|
fn PersonPage::plays(self : PersonPage) -> Bool {
  self.kind() == "DJ" || (self.kind() == "Emcee" && self.no_dj)
}

///|
/// Their solos, and apart from those, routines: solos in a category of their own.
fn PersonPage::solo_tables(self : PersonPage) -> Array[(String, Array[Couple])] {
  let kinds : Map[String, Array[Couple]] = Map([])
  for c in self.solos {
    let kind = if c.solo is Some({ category_override_id: Some(_), .. }) {
      "Routine"
    } else {
      "Solo"
    }
    kinds.get_or_init(kind, () => []).push(c)
  }
  kinds.iter().to_array()
}

///|
/// `Solo#instructors`: the professionals in a solo, but for `but`, whose page it's on. None if
/// that's a student dancing with a professional, who's their partner.
fn PersonPage::solo_instructors(
  self : PersonPage,
  c : Couple,
  but : @rows.Person?,
) -> Array[@rows.Person] {
  if but is Some(person) && is_student(person) {
    let partner = if c.follow.id == person.id { c.lead } else { c.follow }
    if is_professional(partner) {
      return []
    }
  }
  let list = c.formation.map(m => m.1)
  if c.entry.instructor_id.bind(id => self.people.get(id)) is Some(instructor) &&
    !list.iter().any(p => p.id == instructor.id) {
    list.insert(0, instructor)
  }
  for dancer in [c.lead, c.follow] {
    if is_professional(dancer) {
      list.insert(0, dancer)
    }
  }
  list.filter(p => but is None || but.map(b => b.id) != Some(p.id))
}

///|
/// `Solo#partners`: the students in a solo with them, or else its instructors.
fn PersonPage::solo_partners(
  self : PersonPage,
  c : Couple,
) -> Array[@rows.Person] {
  let students = [c.lead, c.follow].filter(p => {
    is_student(p) && p.id != self.person.id
  })
  if students.is_empty() {
    self.solo_instructors(c, None)
  } else {
    students
  }
}

///|
/// Those of a formation who are shown as leading, or as following: every other one, or all on the
/// page of someone who does both.
fn PersonPage::beside(
  self : PersonPage,
  c : Couple,
  leading~ : Bool,
) -> Array[@rows.Person] {
  let both = self.person.role == Some("Both")
  let list = []
  for i, m in c.formation {
    if both || i % 2 == (if leading { 0 } else { 1 }) {
      list.push(m.1)
    }
  }
  list
}

///|
fn PersonPage::studio_of(self : PersonPage, person : @rows.Person) -> String {
  person.studio_id.bind(id => self.studios.get(id)).unwrap_or("")
}

///|
/// Where a solo is edited, or a formation.
fn Site::edit_solo_path(self : Site, c : Couple) -> String {
  let id = c.solo.map(s => s.id).unwrap_or(0)
  let what = if c.formation.is_empty() { "solos" } else { "formations" }
  "\{self.root}/\{what}/\{id}/edit"
}
