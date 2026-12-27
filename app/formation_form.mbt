///|
/// Those in a formation besides the first two, and who can be added.
priv struct Team {
  dancers : Array[Dancer]
  /// Everyone who can be, for the page's script: ids by name.
  professionals : String
  students : String?
}

///|
priv struct Dancer {
  menu : Array[(String, String)]
  id : Int64?
  title : String
}

///|
/// Ids by name, as JSON that can be in a page.
fn ids_by_name(menu : Array[(String, String)]) -> String {
  let ids : Map[String, String] = Map([])
  for each in menu {
    ids[each.1] = each.0
  }
  let items = ids
    .iter()
    .map(each => "\{Json::string(each.0).stringify()}:\{each.1}")
  let json = "{\{items.join(",")}}"
  json
  .replace_all(old="<", new="\\u003c")
  .replace_all(old=">", new="\\u003e")
  .replace_all(old="&", new="\\u0026")
}

///|
/// The form with the others in a formation: None is one that's still to be chosen. Those who are in it are
/// offered even if they no longer would be: the browser would choose the first of a menu without them.
fn Site::with_team(
  self : Site,
  form : EntryForm,
  dancers : Array[Int64?],
) -> EntryForm raise {
  let students = form.students.copy()
  let instructors = form.instructors.copy()
  for dancer in dancers {
    guard dancer is Some(id) else { continue }
    let person : @rows.Person = find(self.db, id)
    if is_student(person) {
      if !students.iter().any(p => p.id == id) {
        students.push(person)
      }
    } else if !instructors.iter().any(m => m.0 == id.to_string()) {
      instructors.push((id.to_string(), display_name(person.name)))
    }
  }
  let menu = students.map(p => (p.id.to_string(), display_name(p.name)))
  let team = {
    dancers: dancers.map(id => {
      if id is Some(_) && students.iter().any(p => Some(p.id) == id) {
        { menu, id, title: "student", }
      } else {
        { menu: instructors, id, title: "instructor", }
      }
    }),
    professionals: ids_by_name(instructors),
    students: if is_student(form.person) || form.person.id == 0 {
      Some(ids_by_name(students.map(p => (p.id.to_string(), p.name))))
    } else {
      None
    },
  }
  { ..form, instructors, students, team: Some(team), }
}

///|
/// Those chosen in a form that's shown again.
fn chosen_dancers(typed : @web.Fields?) -> Array[Int64?]? {
  match typed {
    Some(typed) => Some(formation_of(typed).map(id => Some(id)))
    None => None
  }
}

///|
/// Only a student's form asks whether the instructors dance.
fn floor_for(person : @rows.Person, floor : Bool?) -> Floor {
  if is_professional(person) || person.id == 0 {
    NotAsked
  } else {
    Asked(floor)
  }
}

///|
/// Who stands for nobody. Most events don't have them until they're needed.
fn Site::nobody(self : Site) -> @rows.Person raise {
  let found : @rows.Person? = @rows.by_id(self.db, 0)
  let blank : @rows.Person = @rows.Row::blank()
  found.unwrap_or({
    ..blank,
    name: "Nobody",
    type_: Some("Placeholder"),
    role: Some("both"),
    studio_id: Some(0),
  })
}

///|
/// A new formation: with `primary`, or the studio's own.
fn Site::formation_new(
  self : Site,
  page : Page,
  primary : String?,
  studio : String?,
  errors~ : Array[@web.FieldError] = [],
  typed? : @web.Fields,
) -> Page raise {
  let studio : @rows.Studio? = match studio {
    Some(id) => Some(find(self.db, @web.cast_int(id).unwrap_or(-1)))
    None => None
  }
  let person : @rows.Person = match primary {
    Some("0") => self.nobody()
    Some(id) => self.primary(id)
    None =>
      if studio is None {
        raise @web.BadRequest("primary is missing")
      } else {
        self.nobody()
      }
  }
  let who = self.entry_form(
    person,
    None,
    match studio {
      Some(studio) => Some(studio.id)
      None => person.studio_id
    },
    errors,
    solo=true,
    formation=true,
  )
  // With only one instructor, who's needed for the third, the partner is a student.
  let who = if who.instructors.length() == 1 {
    let student = who.students.iter().find_first(p => p.id != person.id)
    { ..who, partner: student.map(p => p.id), }
  } else {
    who
  }
  let who = self.with_team(who, chosen_dancers(typed).unwrap_or([None]))
  let dances = self.menu("SELECT id, name FROM dances ORDER BY name", [])
  let form = {
    who,
    id: None,
    number: 0,
    numbered: false,
    dances,
    dance: None,
    combos: dances,
    combo: None,
    place: Fixed,
    floor: floor_for(person, Some(true)),
    song: None,
    artist: None,
    file: None,
    routine: false,
    studio: studio.map(s => s.id),
    next: None,
  }
  let title = match studio {
    Some(studio) if person.id == 0 => "\{studio.name} Formation"
    _ => display_name(person.name)
  }
  page.showing(formation_page(self, form.again(typed), title))
}

///|
fn Site::formation_edit(
  self : Site,
  page : Page,
  id : Int64,
  primary : String?,
  heat : String?,
  next : String?,
  errors~ : Array[@web.FieldError] = [],
  typed? : @web.Fields,
) -> Page raise {
  let solo : @rows.Solo = find(self.db, id)
  let at : @rows.Heat = find(self.db, solo.heat_id)
  let entry : @rows.Entry = find(self.db, at.entry_id)
  let primary = match primary {
    Some(id) => Some(self.primary(id))
    None => None
  }
  let rows : Array[@rows.Formation] = @rows.select(
    self.db,
    "WHERE solo_id = ? ORDER BY id",
    [Integer(id)],
  )
  // Their instructor comes first.
  // Once each: the page's script would choose someone else for the second.
  let dancers = Map::from_iter(rows.iter().map(f => (f.person_id, ())))
    .keys()
    .to_array()
  let dancers = match entry.instructor_id.bind(id => dancers.search(id)) {
    Some(at) => [..dancers[at:], ..dancers[:at]]
    None => dancers
  }
  let who = self.with_team(
    self.entry_edit_form(
      entry.id,
      primary,
      None,
      errors~,
      solo=true,
      formation=true,
    ),
    chosen_dancers(typed).unwrap_or(dancers.map(id => Some(id))),
  )
  let floor : Map[Bool, Unit] = Map([])
  for row in rows {
    if is_professional(find(self.db, row.person_id)) {
      floor[row.on_floor] = ()
    }
  }
  let event = who.event
  let dance : @rows.Dance = find(self.db, at.dance_id)
  let dances = self.menu(
    "SELECT id, name FROM dances WHERE \{if event.agenda_based_entries { "\"order\" >= 0" } else { "1" }} ORDER BY name",
    [],
  )
  let form = {
    who,
    id: Some(id),
    number: number_of_heat(at),
    numbered: heat is Some(_) || event.locked,
    dances: with_dance(dances, dance),
    dance: Some(dance.id),
    combos: match solo.combo_dance_id {
      Some(id) => with_dance(dances, find(self.db, id))
      None => dances
    },
    combo: solo.combo_dance_id,
    place: self.place_menu(
      event,
      dance,
      solo.category_override_id,
      pro=self.entry_pro(entry.id),
    ),
    floor: floor_for(
      who.person,
      match floor.keys().to_array() {
        [] => Some(true)
        [all] => Some(all)
        _ => None
      },
    ),
    song: solo.song,
    artist: solo.artist,
    file: self.song_file(id).map(f => f.content_type.unwrap_or("audio/mpeg")),
    routine: false,
    studio: self.entry_studio(entry),
    next: next.bind(own_page),
  }
  let title = if who.person.id != 0 {
    display_name(who.person.name)
  } else {
    let studio = self.db.value(
      "SELECT s.name FROM people p JOIN studios s ON s.id = p.studio_id WHERE p.id = ?",
      [@db.opt_int(entry.instructor_id)],
    )
    match studio.text() {
      Some(name) if entry.lead_id == 0 && entry.follow_id == 0 =>
        "\{name} Formation"
      _ => "Edit Formation"
    }
  }
  page.showing(formation_page(self, form.again(typed), title))
}
