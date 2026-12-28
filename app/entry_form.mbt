///|
/// The form for two people's heats together: who, at what level, and how many of each dance.
priv struct EntryForm {
  form : @web.Form
  event : @rows.Event
  /// None: a new entry.
  id : Int64?
  /// Whose entry it's being entered as.
  person : @rows.Person
  /// Their part, if they dance either.
  role : String?
  /// The partners who dance either as well, for the page's script: a list, or null.
  boths : String
  partners : Array[(String, String)]
  partner : Int64?
  instructors : Array[(String, String)]
  instructor : Int64?
  ages : Array[(String, String)]
  age : Int64?
  levels : Array[(String, String)]
  level : Int64?
  /// The level professionals dance at: the highest, unless they're entered at another.
  top_level : Int64?
  /// The studios that could be billed for it, and which is, if there's a choice.
  studios : Array[(String, String)]
  studio : Int64?
  agenda : Array[DanceMenu]
  columns : Int64
  /// How many of each dance, by category and dance.
  counts : Map[(String, Int64), Int32]
  heats : HeatsNow
  /// The students there are to dance with.
  students : Array[@rows.Person]
  /// The others, if it's for a formation.
  team : Team?
  /// Where to go when it's saved, if not to the person.
  next : String?
}

///|
/// Dances under one heading of the form.
priv struct DanceMenu {
  title : String
  dances : Array[@rows.Dance]
  category : String
}

///|
/// Whether an entry's heats can be removed, or have numbers.
priv enum HeatsNow {
  Unscheduled
  Scheduled
  Scratched
}

///|
let entry_categories : Array[String] = ["Closed", "Open", "Multi", "Solo"]

///|
fn number_of_heat(heat : @rows.Heat) -> Double {
  heat.number.unwrap_or(0)
}

///|
fn heats_now(heats : Array[@rows.Heat]) -> HeatsNow {
  if heats.iter().any(h => number_of_heat(h) < 0) {
    Scratched
  } else if heats.iter().any(h => number_of_heat(h) > 0) {
    Scheduled
  } else {
    Unscheduled
  }
}

///|
/// Which box of the form a heat is counted in. If the form has none for it, that's:
/// - for a part of a competition that's split, the box for the whole. A part is a dance of the same
///   name, with an order below 0.
/// - for a closed heat in an event that has only open ones, or the other way about, the box for the
///   kind it has.
fn box_of(
  event : @rows.Event,
  heat : @rows.Heat,
  dances : Array[@rows.Dance],
  shown : (String, Int64) -> Bool,
) -> (String, Int64) {
  let category = heat.category.unwrap_or("")
  let same = (category, heat.dance_id)
  if shown(category, heat.dance_id) {
    return same
  }
  let other = match category {
    "Closed" if event.include_open && !event.include_closed => "Open"
    "Open" if event.include_closed && !event.include_open => "Closed"
    _ => category
  }
  if shown(other, heat.dance_id) {
    return (other, heat.dance_id)
  }
  guard dances.iter().find_first(d => d.id == heat.dance_id) is Some(dance) &&
    dance.order.unwrap_or(0) < 0 else {
    return same
  }
  match
    dances
    .iter()
    .find_first(d => d.name == dance.name && d.order.unwrap_or(-1) >= 0) {
    Some(whole) => (category, whole.id)
    None => same
  }
}

///|
/// How many heats that haven't been scratched are in each box.
fn count_heats(
  event : @rows.Event,
  heats : Array[@rows.Heat],
  dances : Array[@rows.Dance],
  shown : (String, Int64) -> Bool,
) -> Map[(String, Int64), Int32] {
  let counts : Map[(String, Int64), Int32] = Map([])
  for heat in heats {
    if number_of_heat(heat) >= 0 {
      let key = box_of(event, heat, dances, shown)
      counts[key] = counts.get(key).unwrap_or(0) + 1
    }
  }
  counts
}

///|
fn Site::heats_in(self : Site, entry : Int64) -> Array[@rows.Heat] raise {
  @rows.select(self.db, "WHERE entry_id = ? ORDER BY id", [Integer(entry)])
}

///|
/// The student, or a formation's first: whose studio may change the entry.
fn Site::entry_studio(self : Site, entry : @rows.Entry) -> Int64? raise {
  let lead : @rows.Person = find(self.db, entry.lead_id)
  if is_professional(lead) || lead.id == 0 {
    if entry.follow_id == 0 {
      self.db
      .value(
        "SELECT p.studio_id FROM formations f JOIN solos s ON s.id = f.solo_id JOIN people p ON p.id = f.person_id WHERE s.heat_id = (SELECT min(id) FROM heats WHERE entry_id = ?) ORDER BY p.type IS NOT 'Student', f.id LIMIT 1",
        [Integer(entry.id)],
      )
      .int()
    } else {
      let follow : @rows.Person = find(self.db, entry.follow_id)
      follow.studio_id
    }
  } else {
    lead.studio_id
  }
}

///|
/// The studios whose people can dance with a studio's: its own first, then those it's paired with.
fn Site::with_pairs(self : Site, studio : Int64?) -> Array[Int64] raise {
  guard studio is Some(id) else { return [] }
  let pairs = self.db
    .query(
      "SELECT studio1_id, 1 AS side, id FROM studio_pairs WHERE studio2_id = ?1 UNION ALL SELECT studio2_id, 2, id FROM studio_pairs WHERE studio1_id = ?1 ORDER BY side, id",
      [Integer(id)],
    )
    .filter_map(r => r[0].int())
  let once = Map::from_iter(pairs.iter().map(p => (p, ())))
  [id, ..once.keys()]
}

///|
/// People as a menu, by the name they're shown with. As in showcase, of two with the same name only
/// the last can be chosen.
fn people_menu(people : Array[@rows.Person]) -> Array[(String, String)] {
  let menu : Map[String, String] = Map([])
  for p in people {
    menu[display_name(p.name)] = p.id.to_string()
  }
  menu.iter().map(m => (m.1, m.0)).to_array()
}

///|
/// The form for `person`. `entry`: one that's there already, with its heats. `studio`: whose people
/// they can dance with, if not their own studio's. `solo`: for a solo's form, which asks who's in it
/// the same way, but has levels of its own and no list of dances. `formation`: also for more than two,
/// where anyone may be asked, whichever part they dance.
fn Site::entry_form(
  self : Site,
  person : @rows.Person,
  entry : (@rows.Entry, Array[@rows.Heat])?,
  studio : Int64?,
  errors : Array[@web.FieldError],
  counts? : Map[(String, Int64), Int32],
  next? : String,
  solo~ : Bool = false,
  formation~ : Bool = false,
) -> EntryForm raise {
  let event = self.event()
  let studios = self.with_pairs(studio)
  let ids = studios.map(i => i.to_string())
  let own = ids.get(0).unwrap_or("NULL")
  let paired = ids[1:].to_owned().join(", ")
  let all = ids.join(", ")
  let follows = entry is Some((e, _)) &&
    e.follow_id == person.id &&
    e.lead_id != person.id
  let (roles, role) = match person.role {
    Some("Leader") => ("('Follower', 'Both')", None)
    Some("Follower") => ("('Leader', 'Both')", None)
    _ =>
      (
        "('Leader', 'Follower', 'Both')",
        Some(if follows { "Follower" } else { "Leader" }),
      )
  }
  let roles = if formation { "('Leader', 'Follower', 'Both')" } else { roles }
  let of = (kind, where_) => {
    let found : Array[@rows.Person] = @rows.select(
      self.db,
      "WHERE type = '\{kind}' AND \{where_} AND role IN \{roles} ORDER BY name",
      [],
    )
    found
  }
  let professionals = of("Professional", "studio_id IN (\{all})")
  let students = if is_professional(person) {
    []
  } else {
    [
      ..of("Student", "studio_id IN (\{own})"),
      ..of("Student", "studio_id IN (\{paired})"),
    ]
  }
  let others = if is_professional(person) {
    let known = by(professionals, p => p.id)
    of("Professional", "1").filter(p => !known.contains(p.id))
  } else {
    students
  }
  // Someone with the same surname first.
  let everyone = [..professionals, ..others]
  let family = "\{last_name(person.name)},"
  let spouse = everyone.iter().find_first(p => p.name.has_prefix(family))
  let partners = match spouse {
    Some(spouse) => [spouse, ..everyone.filter(p => p.id != spouse.id)]
    None => everyone
  }
  let partners = partners.filter(p => p.id != person.id)
  let boths = if person.role == Some("Both") {
    "[\{partners.filter(p => p.role == Some("Both")).map(p => p.id.to_string()).join(",")}]"
  } else {
    "null"
  }
  let nobody : @rows.Person? = @rows.by_id(self.db, 0)
  let alone = event.partnerless_entries &&
    is_student(person) &&
    nobody is Some(_)
  let menu = people_menu(partners)
  let menu = if alone { [("0", "Nobody"), ..menu] } else { menu }
  let teachers : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE type = 'Professional' AND studio_id IN (\{all}) ORDER BY id",
    [],
  )
  teachers.stable_sort_by((a, b) => {
    display_name(a.name).lexical_compare(display_name(b.name))
  })
  let levels = match event.solo_level_id {
    Some(first) =>
      self.menu(
        "SELECT id, name FROM levels WHERE id \{if solo { ">=" } else { "<" }} ? ORDER BY id",
        [Integer(first)],
      )
    None => self.menu("SELECT id, name FROM levels ORDER BY id", [])
  }
  let everyone = (menu : Array[(String, String)], all) => {
    if formation {
      [..menu, ("0", all)]
    } else {
      menu
    }
  }
  let start = {
    form: { model: if solo { "solo" } else { "entry" }, errors, },
    event,
    id: None,
    person,
    role: if person.id == 0 {
      None
    } else {
      role
    },
    boths,
    partners: menu,
    partner: if alone && !solo {
      Some(0)
    } else {
      None
    },
    instructors: people_menu(teachers),
    instructor: None,
    ages: everyone(
      self.menu("SELECT id, description FROM ages ORDER BY id", []),
      "All Ages",
    ),
    age: person.age_id,
    levels: everyone(levels, "All Levels"),
    level: person.level_id,
    top_level: self.db.value("SELECT max(id) FROM levels", []).int(),
    studios: [],
    studio: None,
    agenda: if solo {
      []
    } else {
      self.dance_menus(event, is_professional(person))
    },
    columns: self.db.value("SELECT max(col) FROM dances", []).int().unwrap_or(4),
    counts: counts.unwrap_or(Map([])),
    heats: Unscheduled,
    students,
    team: None,
    next,
  }
  match entry {
    None => start
    Some((entry, heats)) => {
      let dances : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY id", [])
      let shown = (category, id) => {
        start
        .menus()
        .iter()
        .any(m => m.category == category && m.dances.iter().any(d => d.id == id))
      }
      {
        ..start,
        id: Some(entry.id),
        partner: Some(if follows { entry.lead_id } else { entry.follow_id }),
        instructor: entry.instructor_id,
        age: Some(entry.age_id),
        level: Some(entry.level_id),
        top_level: Some(entry.level_id),
        counts: counts.unwrap_or(count_heats(event, heats, dances, shown)),
        heats: heats_now(heats),
      }
    }
  }
}

///|
/// Whose entry it is: a student, if there's one.
fn Site::entered_as(
  self : Site,
  entry : @rows.Entry,
  primary : @rows.Person?,
) -> @rows.Person raise {
  // Nobody may be a student too, but it isn't theirs.
  let dances = (person : @rows.Person) => is_student(person) && person.id != 0
  // Someone else in a formation isn't either: they'd take the place of one of the couple.
  if primary is Some(person) &&
    dances(person) &&
    (person.id == entry.lead_id || person.id == entry.follow_id) {
    return person
  }
  let follow : @rows.Person = find(self.db, entry.follow_id)
  if dances(follow) {
    follow
  } else {
    find(self.db, entry.lead_id)
  }
}

///|
fn Site::entry_edit_form(
  self : Site,
  id : Int64,
  primary : @rows.Person?,
  next : String?,
  errors~ : Array[@web.FieldError] = [],
  solo~ : Bool = false,
  formation~ : Bool = false,
) -> EntryForm raise {
  self.form_of_entry(
    find(self.db, id),
    primary,
    next,
    errors~,
    solo~,
    formation~,
  )
}

///|
/// The same for an entry that may not be saved yet. `whose`: the entry whose studio's people can be
/// chosen, if that's another.
fn Site::form_of_entry(
  self : Site,
  entry : @rows.Entry,
  primary : @rows.Person?,
  next : String?,
  errors~ : Array[@web.FieldError],
  solo~ : Bool = false,
  formation~ : Bool = false,
  whose~ : @rows.Entry = entry,
) -> EntryForm raise {
  let person = self.entered_as(entry, primary)
  let heats = self.heats_in(entry.id)
  let studio = if solo && !formation {
    self.solo_studio(whose)
  } else {
    self.entry_studio(whose)
  }
  let form = self.entry_form(
    person,
    Some((entry, heats)),
    studio,
    errors,
    next?,
    solo~,
    formation~,
  )
  // A studio's own formation doesn't ask who the first two are.
  if formation && person.id == 0 {
    return form
  }
  let event = form.event
  let partner : @rows.Person = find(self.db, form.partner.unwrap_or(0))
  let add = (menu : Array[(String, String)]) => {
    let name = display_name(partner.name)
    let same = menu.iter().any(m => m.1 == name)
    if same {
      menu.map(m => if m.1 == name { (partner.id.to_string(), name) } else { m })
    } else {
      [..menu, (partner.id.to_string(), name)]
    }
  }
  let offered = form.partners.iter().any(p => p.0 == partner.id.to_string())
  let form = if offered {
    form
  } else {
    {
      ..form,
      partners: add(form.partners),
      instructors: if is_professional(partner) {
        add(form.instructors)
      } else {
        form.instructors
      },
    }
  }
  let instructor : @rows.Person? = match entry.instructor_id {
    Some(id) => @rows.by_id(self.db, id)
    None => None
  }
  // What it has now is offered too, even if it no longer would be. The browser would choose the first
  // of a menu that doesn't have it, and the entry would be changed without anyone meaning to.
  let keep = (menu : Array[(String, String)], id : Int64, name : String) => {
    let id = id.to_string()
    if menu.iter().any(m => m.0 == id) {
      menu
    } else {
      [..menu, (id, name)]
    }
  }
  let level : @rows.Level? = @rows.by_id(self.db, entry.level_id)
  let form = {
    ..form,
    instructors: match instructor {
      Some(i) => keep(form.instructors, i.id, display_name(i.name))
      None => form.instructors
    },
    levels: match level {
      Some(l) => keep(form.levels, l.id, l.name)
      None => form.levels
    },
  }
  // A solo's form doesn't ask who's billed.
  if solo || (is_professional(person) && is_professional(partner)) {
    return form
  }
  // Also the one it has now, so that a mistake can be put right.
  let billed : Map[Int64, Unit] = Map([])
  for
    studio in [
      person.studio_id,
      partner.studio_id,
      instructor.bind(i => i.studio_id),
      entry.studio_id,
    ] {
    if studio is Some(studio) {
      billed[studio] = ()
    }
  }
  if billed.length() < 2 {
    return form
  }
  let names = names_by_id(self.db, "SELECT id, name FROM studios", [])
  let (lead, follow) = if entry.lead_id == person.id {
    (person, partner)
  } else {
    (partner, person)
  }
  let studio = invoice_studio(entry, lead, follow, instructor, event)
  let menu = billed
    .keys()
    .map(id => (id.to_string(), names.get(id).unwrap_or("")))
    .to_array()
  {
    ..form,
    // Two studios may each pay half.
    studios: if studio is None {
      [("", "Split"), ..menu]
    } else {
      menu
    },
    studio,
  }
}

///|
/// The dances to choose from. Where the agenda is by who dances, or is entered from, it's in the
/// agenda's order; else all of them, closed and open, and then the multi-dances.
fn Site::dance_menus(
  self : Site,
  event : @rows.Event,
  pro : Bool,
) -> Array[DanceMenu] raise {
  let dances : Array[@rows.Dance] = @rows.select(
    self.db,
    "ORDER BY \"order\"",
    [],
  )
  let singles = dances.filter(d => d.heat_length is None)
  let multis = dances.filter(d => {
    d.heat_length is Some(_) && d.order.unwrap_or(0) >= 1
  })
  let categories : Array[@rows.Category] = @rows.select(
    self.db,
    "ORDER BY \"order\"",
    [],
  )
  let in_ = (d : @rows.Dance, kind) => {
    match kind {
      "Closed" =>
        if pro {
          d.pro_closed_category_id
        } else {
          d.closed_category_id
        }
      "Open" => if pro { d.pro_open_category_id } else { d.open_category_id }
      "Solo" => if pro { d.pro_solo_category_id } else { d.solo_category_id }
      _ => if pro { d.pro_multi_category_id } else { d.multi_category_id }
    }
  }
  // Whether each category has heats of only one kind.
  let mut clean = !categories.iter().any(c => c.routines == Some(true))
  let used : Map[Int64, String] = Map([])
  for kind in entry_categories {
    for d in [..singles, ..multis] {
      if in_(d, kind) is Some(category) {
        if used.get(category) is Some(other) && other != kind {
          clean = false
        }
        used[category] = kind
      }
    }
  }
  if !(event.agenda_based_entries || (pro && clean)) {
    let menus = [
      { title: "CLOSED CATEGORY", dances: singles, category: "Closed", },
      { title: "OPEN CATEGORY", dances: singles, category: "Open", },
    ]
    if !multis.is_empty() {
      menus.push({ title: "MULTI CATEGORY", dances: multis, category: "Multi", })
    }
    return menus
  }
  let menus = []
  for c in categories {
    if c.pro != pro {
      continue
    }
    // In this order here, though not anywhere else.
    let kinds = ["Closed", "Open", "Solo", "Multi"].filter_map(category => {
      let dances = dances.filter(d => in_(d, category) == Some(c.id))
      if dances.is_empty() {
        None
      } else {
        Some({ title: c.name, dances, category, })
      }
    })
    for kind in kinds {
      menus.push(
        if kinds.length() > 1 {
          { ..kind, title: "\{c.name} - \{kind.category}", }
        } else {
          kind
        },
      )
    }
  }
  menus
}

///|
/// Those headings that the event has heats for.
fn EntryForm::menus(self : EntryForm) -> Array[DanceMenu] {
  self.agenda.filter(m => {
    !(m.title == "CLOSED CATEGORY" && !self.event.include_closed) &&
    !(m.title == "OPEN CATEGORY" && !self.event.include_open)
  })
}

///|
/// Someone named in the address or a form, who has to be there.
fn Site::primary(self : Site, id : String) -> @rows.Person raise {
  find(self.db, @web.cast_int(id).unwrap_or(-1))
}

///|
fn Site::entry_new(self : Site, page : Page, primary : String?) -> Page raise {
  guard primary is Some(primary) else {
    raise @web.BadRequest("primary is missing")
  }
  let person = self.primary(primary)
  page.showing(
    entry_edit(self, self.entry_form(person, None, person.studio_id, [])),
  )
}

///|
fn Site::entry_edit(
  self : Site,
  page : Page,
  id : Int64,
  primary : String?,
  next : String?,
) -> Page raise {
  let primary = match primary {
    Some(id) => Some(self.primary(id))
    None => None
  }
  page.showing(entry_edit(self, self.entry_edit_form(id, primary, next)))
}

///|
fn Site::entry_show(self : Site, page : Page, id : Int64) -> Page raise {
  let entry : @rows.Entry = find(self.db, id)
  page.showing(entry_show(self, page, entry))
}

///|
/// An entry of two students, for the list of them.
priv struct CoupleEntry {
  entry : @rows.Entry
  lead : @rows.Person
  follow : @rows.Person
  instructor : @rows.Person?
  level : String
  age : String
}

///|
fn Site::entries_of_couples(self : Site, page : Page) -> Page raise {
  let entries : Array[@rows.Entry] = @rows.select(
    self.db,
    "INNER JOIN people l ON l.id = entries.lead_id INNER JOIN people f ON f.id = entries.follow_id WHERE l.type = 'Student' AND f.type = 'Student' ORDER BY l.name",
    [],
  )
  let people : Array[@rows.Person] = @rows.select(self.db, "", [])
  let people = by(people, p => p.id)
  let levels = names_by_id(self.db, "SELECT id, name FROM levels", [])
  let ages = names_by_id(self.db, "SELECT id, category FROM ages", [])
  let list = entries.filter_map(entry => {
    guard people.get(entry.lead_id) is Some(lead) &&
      people.get(entry.follow_id) is Some(follow) else {
      return None
    }
    Some({
      entry,
      lead,
      follow,
      instructor: entry.instructor_id.bind(id => people.get(id)),
      level: levels.get(entry.level_id).unwrap_or(""),
      age: ages.get(entry.age_id).unwrap_or(""),
    })
  })
  page.showing(entries_couples(self, page, list))
}
