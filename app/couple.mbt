///|
/// A couple in a heat, with everyone and everything about them that judging needs.
priv struct Couple {
  heat : @rows.Heat
  entry : @rows.Entry
  lead : @rows.Person
  follow : @rows.Person
  /// Who's judged: the student, or a formation's first student.
  subject : @rows.Person
  /// The subject's studio.
  studio : @rows.Studio?
  /// The other dancer's, if they're judged too.
  studio_of : (@rows.Person) -> String
  age : String
  level : @rows.Level?
  solo : @rows.Solo?
  /// The others in a formation, on the floor or not.
  formation : Array[(@rows.Formation, @rows.Person)]
}

///|
/// What couples are put together from, by id.
priv struct Everyone {
  people : Map[Int64, @rows.Person]
  studios : Map[Int64, @rows.Studio]
}

///|
/// The rows by a number of theirs.
fn[T] by(rows : Array[T], key : (T) -> Int64) -> Map[Int64, T] {
  Map::from_iter(rows.iter().map(r => (key(r), r)))
}

///|
/// The couples in the heats that `which` picks, such as "number = ?", in the order they were entered.
fn couples(
  db : @db.Db,
  which : String,
  args : Array[@db.Value],
) -> (Array[Couple], Everyone) raise {
  let twice = [..args, ..args]
  let heats : Array[@rows.Heat] = @rows.select(
    db,
    "WHERE \{which} ORDER BY id",
    args,
  )
  let these = "SELECT entry_id FROM heats WHERE \{which}"
  let entries : Array[@rows.Entry] = @rows.select(
    db,
    "WHERE id IN (\{these})",
    args,
  )
  let entries = by(entries, e => e.id)
  let solos : Array[@rows.Solo] = @rows.select(
    db,
    "WHERE heat_id IN (SELECT id FROM heats WHERE \{which}) ORDER BY id DESC",
    args,
  )
  let solos = by(solos, s => s.heat_id)
  let formations : Array[@rows.Formation] = @rows.select(db, "ORDER BY id", [])
  let members : Map[Int64, Array[@rows.Formation]] = Map([])
  for f in formations {
    members.get_or_init(f.solo_id, () => []).push(f)
  }
  let people : Array[@rows.Person] = @rows.select(
    db,
    "WHERE id IN (SELECT lead_id FROM entries WHERE id IN (\{these})) OR id IN (SELECT follow_id FROM entries WHERE id IN (\{these})) OR id IN (SELECT person_id FROM formations)",
    twice,
  )
  let people = by(people, p => p.id)
  let studios : Array[@rows.Studio] = @rows.select(db, "", [])
  let studios = by(studios, s => s.id)
  let ages : Array[@rows.Age] = @rows.select(db, "", [])
  let ages = by(ages, a => a.id)
  let levels : Array[@rows.Level] = @rows.select(db, "", [])
  let levels = by(levels, l => l.id)
  // Who's in the first heat of each entry that has only a formation.
  let firsts : Map[Int64, Array[Int64]] = Map([])
  for
    r in db.query(
      "SELECT h.entry_id, f.person_id FROM entries e JOIN heats h ON h.entry_id = e.id JOIN solos s ON s.heat_id = h.id JOIN formations f ON f.solo_id = s.id WHERE e.lead_id = 0 AND e.follow_id = 0 AND h.id = (SELECT min(id) FROM heats WHERE entry_id = e.id) ORDER BY f.id",
      [],
    ) {
    if r is [Integer(entry), Integer(person), ..] {
      firsts.get_or_init(entry, () => []).push(person)
    }
  }
  let list = []
  for heat in heats {
    guard entries.get(heat.entry_id) is Some(entry) &&
      people.get(entry.lead_id) is Some(lead) &&
      people.get(entry.follow_id) is Some(follow) else {
      continue
    }
    let solo = solos.get(heat.id)
    let formation = match solo {
      Some(solo) =>
        members
        .get(solo.id)
        .unwrap_or([])
        .filter_map(f => people.get(f.person_id).map(p => (f, p)))
      None => []
    }
    // An entry's subject is the same in all its heats: a formation goes by its first.
    let known = firsts
      .get(entry.id)
      .unwrap_or([])
      .filter_map(id => people.get(id))
    let subject = if lead.type_ == Some("Professional") {
      follow
    } else if lead.id != 0 {
      lead
    } else if follow.id != 0 {
      follow
    } else {
      match known.iter().find_first(is_student) {
        Some(student) => student
        None => known.get(0).unwrap_or(lead)
      }
    }
    list.push({
      heat,
      entry,
      lead,
      follow,
      subject,
      studio: subject.studio_id.bind(id => studios.get(id)),
      studio_of: p => {
        p.studio_id.bind(id => studios.get(id)).map(s => s.name).unwrap_or("")
      },
      age: ages.get(entry.age_id).bind(a => a.category).unwrap_or(""),
      level: levels.get(entry.level_id),
      solo,
      formation,
    })
  }
  (list, { people, studios, })
}

///|
fn is_student(person : @rows.Person) -> Bool {
  person.type_ == Some("Student")
}

///|
fn is_professional(person : @rows.Person) -> Bool {
  person.type_ == Some("Professional")
}

///|
/// Whether no student is judged.
fn Couple::pro(self : Couple) -> Bool {
  !is_student(self.subject)
}

///|
fn Couple::number(self : Couple) -> Double {
  self.heat.number.unwrap_or(0)
}

///|
fn Couple::placed(self : Couple) -> Placed {
  {
    number: self.number(),
    category: self.heat.category.unwrap_or(""),
    dance: self.heat.dance_id,
    pro: self.pro(),
    own: self.solo.bind(s => s.category_override_id),
  }
}

///|
/// `Level#initials`: the capitals and digits of its name.
fn Couple::initials(self : Couple) -> String {
  match self.level {
    Some({ id: 0, .. }) => "*"
    Some(level) =>
      String::from_iter(
        level.name.iter().filter(c => c is ('A'..<='Z' | '0'..<='9')),
      )
    None => ""
  }
}

///|
/// The student's part: G or L (gentleman, lady), L or F (leader, follower), or AC, an amateur couple.
fn Couple::part(self : Couple, event : @rows.Event) -> String {
  let gentleman = event.pro_am == "G"
  if is_professional(self.follow) {
    if gentleman {
      "G"
    } else {
      "L"
    }
  } else if is_professional(self.lead) {
    if gentleman {
      "L"
    } else {
      "F"
    }
  } else {
    "AC"
  }
}

///|
/// `Entry#subject_category`: "L - A1".
fn Couple::category(self : Couple, event : @rows.Event) -> String {
  if self.pro() {
    "-"
  } else if event.track_ages {
    "\{self.part(event)} - \{self.age}"
  } else {
    self.part(event)
  }
}

///|
/// What the judges see a couple's category as.
fn Couple::judged_as(self : Couple, event : @rows.Event) -> String {
  if self.pro() {
    "Pro"
  } else {
    "\{self.category(event)} - \{self.initials()}"
  }
}

///|
/// Couples of the same class are judged against one another; those in solos aren't.
fn Couple::contested(self : Couple, event : @rows.Event) -> String? {
  if self.heat.category == Some("Solo") {
    None
  } else if self.pro() {
    Some("- PRO -")
  } else {
    let age = if event.track_ages { " - \{self.age}" } else { "" }
    Some("\{self.part(event)} - \{self.initials()}\{age}")
  }
}
