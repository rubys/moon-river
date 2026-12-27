///|
/// What lists of people show of them besides their own rows, by id.
priv struct Directory {
  studios : Map[Int64, String]
  levels : Map[Int64, String]
  ages : Map[Int64, String]
  /// Who's in an entry or a formation.
  entered : Map[Int64, Unit]
  /// The types of people there are packages for.
  offered : Map[String, Unit]
}

///|
fn names_by_id(
  db : @db.Db,
  sql : String,
  args : Array[@db.Value],
) -> Map[Int64, String] raise {
  Map::from_iter(
    db
    .query(sql, args)
    .iter()
    .map(r => (r[0].int().unwrap_or(0), r[1].text().unwrap_or(""))),
  )
}

///|
fn directory(db : @db.Db) -> Directory raise {
  {
    studios: names_by_id(db, "SELECT id, name FROM studios", []),
    levels: names_by_id(db, "SELECT id, name FROM levels", []),
    ages: names_by_id(db, "SELECT id, description FROM ages", []),
    entered: Map::from_iter(
      db
      .query(
        "SELECT lead_id FROM entries UNION SELECT follow_id FROM entries UNION SELECT person_id FROM formations",
        [],
      )
      .iter()
      .filter_map(r => r[0].int().map(id => (id, ()))),
    ),
    offered: Map::from_iter(
      db
      .query("SELECT DISTINCT type FROM billables", [])
      .iter()
      .filter_map(r => r[0].text().map(kind => (kind, ()))),
    ),
  }
}

///|
/// `Person#active?`: whether they'll do anything at the event.
fn Directory::active(self : Directory, person : @rows.Person) -> Bool {
  match person.type_ {
    Some("Guest" | "Franchisee" | "Studio Staff" as kind) =>
      person.package_id is Some(_) || !self.offered.contains(kind)
    Some("Student" | "Professional") => self.entered.contains(person.id)
    _ => true
  }
}

///|
fn Directory::studio(self : Directory, person : @rows.Person) -> String {
  person.studio_id.bind(id => self.studios.get(id)).unwrap_or("")
}

///|
/// A list of people, and how much each is in.
priv struct PeopleList {
  /// What the list is of. None: everyone.
  title : String?
  people : Array[@rows.Person]
  directory : Directory
  heats : Map[Int64, Int64]
  solos : Map[Int64, Int64]
  multis : Map[Int64, Int64]
  /// The heats of amateur couples a professional teaches, on the list of professionals.
  couples : Map[Int64, Int64]
  track_ages : Bool
  option : ListedOption?
}

///|
/// The option whose list this is.
priv struct ListedOption {
  id : Int64
  /// Those who chose it themselves, or have a table for it.
  chosen : Map[Int64, Unit]
  /// The packages that include it, as "Student: Gold (12)".
  packages : Array[(Int64, String)]
  /// How many go without.
  missing : Int32
}

///|
fn PeopleList::students(self : PeopleList) -> Bool {
  self.title == Some("Students")
}

///|
fn PeopleList::professionals(self : PeopleList) -> Bool {
  self.title == Some("Professionals")
}

///|
fn PeopleList::roles(self : PeopleList) -> Bool {
  self.people.iter().any(p => !blank(p.role))
}

///|
fn PeopleList::levels(self : PeopleList) -> Bool {
  !self.professionals() && self.people.iter().any(p => p.level_id is Some(_))
}

///|
fn PeopleList::ages(self : PeopleList) -> Bool {
  self.track_ages &&
  !self.professionals() &&
  self.people.iter().any(p => p.age_id is Some(_))
}

///|
fn PeopleList::in_heats(self : PeopleList) -> Bool {
  !self.heats.is_empty()
}

///|
/// Everything they're in, counting the couples they teach.
fn PeopleList::total(self : PeopleList, id : Int64) -> Int64 {
  [self.heats, self.solos, self.multis, self.couples]
  .iter()
  .fold(init=0L, (sum, counts) => sum + counts.get(id).unwrap_or(0))
}

///|
/// Why a row is marked, if it is: its class and its title.
fn PeopleList::mark(
  self : PeopleList,
  person : @rows.Person,
) -> (String, String)? {
  let idle = !self.heats.contains(person.id) &&
    !self.solos.contains(person.id) &&
    !self.multis.contains(person.id)
  if idle || !self.directory.active(person) {
    Some(("bg-slate-200", "no entries defined"))
  } else if self.included(person) {
    Some(("group", "already included in package"))
  } else {
    None
  }
}

///|
/// Whether they have the option only because their package includes it.
fn PeopleList::included(self : PeopleList, person : @rows.Person) -> Bool {
  self.option is Some(option) && !option.chosen.contains(person.id)
}

///|
/// The order a list is asked for in, as SQL. What's sorted by heats, solos and multis is sorted
/// again once they're counted.
fn people_order(sort : String?) -> String raise {
  match sort {
    None => "name COLLATE NOCASE"
    Some("studio") => "studios.name"
    Some("age") => "age_id"
    Some("level") => "level_id"
    Some("heats" | "solos" | "multis" | "name") => "name"
    Some("type" | "role" | "back" as column) => column
    Some(other) => raise @web.BadRequest("can't sort by \{other}")
  }
}

///|
/// The people that `where_` picks, sorted. The joins are Rails' own, which decide the order of those
/// that sort alike.
fn sorted_people(
  db : @db.Db,
  where_ : String,
  args : Array[@db.Value],
  sort : String?,
) -> Array[@rows.Person] raise {
  let order = people_order(sort)
  let join = if order == "studios.name" {
    "LEFT OUTER JOIN studios ON studios.id = people.studio_id"
  } else {
    ""
  }
  @rows.select(db, "\{join} \{where_} ORDER BY \{order}", args)
}

///|
/// Shows a list, once their heats are counted.
fn Site::people_list(
  self : Site,
  page : Page,
  title : String?,
  people : Array[@rows.Person],
  sort : String?,
  couples~ : Map[Int64, Int64] = Map([]),
  option? : ListedOption,
) -> Page raise {
  let listed = by(people, p => p.id)
  let heats = Map([])
  let solos = Map([])
  let multis = Map([])
  for
    r in self.db.query(
      (
        #|SELECT person, category, sum(n) FROM (
        #|  SELECT e.follow_id AS person, h.category, count(*) AS n FROM heats h JOIN entries e ON e.id = h.entry_id WHERE h.number >= 0 GROUP BY 1, 2
        #|  UNION ALL
        #|  SELECT e.lead_id, h.category, count(*) FROM heats h JOIN entries e ON e.id = h.entry_id WHERE h.number >= 0 GROUP BY 1, 2
        #|  UNION ALL
        #|  SELECT person_id, 'Solo', count(*) FROM formations GROUP BY 1)
        #|GROUP BY 1, 2
      ),
      [],
    ) {
    guard r is [Integer(person), kind, Integer(n)] && listed.contains(person) else {
      continue
    }
    let counts : Map[Int64, Int64] = match kind {
      Text("Solo") => solos
      Text("Multi") => multis
      _ => heats
    }
    counts[person] = counts.get(person).unwrap_or(0) + n
  }
  let counted = match sort {
    Some("heats") => Some(heats)
    Some("solos") => Some(solos)
    Some("multis") => Some(multis)
    _ => None
  }
  if counted is Some(counts) {
    let count = (p : @rows.Person) => counts.get(p.id).unwrap_or(0)
    people.stable_sort_by((a, b) => count(a).compare(count(b)))
  }
  page.showing(
    people_index(self, page, {
      title,
      people,
      directory: directory(self.db),
      heats,
      solos,
      multis,
      couples,
      track_ages: self.event().track_ages,
      option,
    }),
  )
}

///|
/// A list of people by name alone, without their ages or how much they're in.
fn Site::people_named(
  self : Site,
  page : Page,
  title : String,
  people : Array[@rows.Person],
) -> Page raise {
  page.showing(
    people_index(self, page, {
      title: Some(title),
      people,
      directory: directory(self.db),
      heats: Map([]),
      solos: Map([]),
      multis: Map([]),
      couples: Map([]),
      track_ages: false,
      option: None,
    }),
  )
}

///|
/// Everyone, or those of an age, level, type and role.
fn Site::people_index(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Page raise {
  let title = []
  let where_ = []
  let args : Array[@db.Value] = []
  let number = name => {
    params.get(name).map(id => @web.cast_int(id).unwrap_or(0))
  }
  if number("age") is Some(id) {
    let age : @rows.Age = find(self.db, id)
    title.push("Age \{age.description.unwrap_or("")}")
    where_.push("people.age_id = ?")
    args.push(Integer(id))
  }
  if number("level") is Some(id) {
    let level : @rows.Level = find(self.db, id)
    title.push(level.name)
    where_.push("people.level_id = ?")
    args.push(Integer(id))
  }
  for column in ["type", "role"] {
    if params.get(column) is Some(value) {
      title.push(value)
      where_.push("people.\{column} = ?")
      args.push(Text(value))
    }
  }
  let sort = params.get("sort")
  let some = !where_.is_empty()
  let where_ = if some { "WHERE \{where_.join(" AND ")}" } else { "" }
  self.people_list(
    page,
    if some {
      Some(title.join(" "))
    } else {
      None
    },
    sorted_people(self.db, where_, args, sort),
    sort,
  )
}

///|
/// Everyone of one type.
fn Site::people_of(
  self : Site,
  page : Page,
  kind : String,
  sort : String?,
) -> Page raise {
  self.people_list(
    page,
    Some("\{kind}s"),
    sorted_people(self.db, "WHERE people.type = ?", [Text(kind)], sort),
    sort,
  )
}

///|
fn Site::professionals(self : Site, page : Page, sort : String?) -> Page raise {
  let people = if sort == Some("amcouples") {
    // Those with the most heats of amateur couples first, then the others by name.
    let first : Array[@rows.Person] = @rows.select(
      self.db,
      "INNER JOIN entries ON entries.instructor_id = people.id INNER JOIN heats ON heats.entry_id = entries.id GROUP BY people.id ORDER BY COUNT(heats.id) DESC",
      [],
    )
    let seen = by(first, p => p.id)
    let all = sorted_people(
      self.db,
      "WHERE people.type = 'Professional'",
      [],
      Some("name"),
    )
    [..first, ..all.filter(p => !seen.contains(p.id))]
  } else {
    sorted_people(self.db, "WHERE people.type = 'Professional'", [], sort)
  }
  let couples = Map::from_iter(
    self.db
    .query(
      "SELECT e.instructor_id, count(*) FROM heats h JOIN entries e ON e.id = h.entry_id WHERE e.instructor_id IS NOT NULL GROUP BY 1",
      [],
    )
    .iter()
    .map(r => (r[0].int().unwrap_or(0), r[1].int().unwrap_or(0))),
  )
  self.people_list(page, Some("Professionals"), people, sort, couples~)
}

///|
/// Who has a package, or an option, whether they chose it or their package includes it.
fn Site::people_with(
  self : Site,
  page : Page,
  id : Int64,
  sort : String?,
) -> Page raise {
  let package_ : @rows.Billable = find(self.db, id)
  let title = Some("\{package_.type_.unwrap_or("")} - \{package_.name}")
  guard package_.type_ == Some("Option") else {
    return self.people_list(
      page,
      title,
      sorted_people(
        self.db,
        "WHERE people.package_id = ?",
        [Integer(id)],
        Some("name"),
      ),
      sort,
    )
  }
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE id IN (SELECT person_id FROM person_options WHERE option_id = ?1) OR package_id IN (SELECT package_id FROM package_includes WHERE option_id = ?1) ORDER BY name, id",
    [Integer(id)],
  )
  let chosen = Map::from_iter(
    self.db
    .query("SELECT person_id FROM person_options WHERE option_id = ?", [
      Integer(id),
    ])
    .iter()
    .map(r => (r[0].int().unwrap_or(0), ())),
  )
  let packages = self.db
    .query(
      "SELECT b.id, b.type, b.name, (SELECT count(*) FROM people WHERE package_id = b.id) FROM package_includes i JOIN billables b ON b.id = i.package_id WHERE i.option_id = ? ORDER BY b.type, b.\"order\", i.id",
      [Integer(id)],
    )
    .map(r => {
      (
        r[0].int().unwrap_or(0),
        "\{r[1].text().unwrap_or("")}: \{r[2].text().unwrap_or("")} (\{r[3].int().unwrap_or(0)})",
      )
    })
  let missing = self.db.count("SELECT count(*) FROM people \{WITHOUT}", [
    Integer(id),
  ])
  self.people_list(page, title, people, sort, option={
    id,
    chosen,
    packages,
    missing: missing.to_int(),
  })
}

///|
/// Takes an option back from someone who chose it.
fn Site::remove_option(
  self : Site,
  id : Int64,
  option : String?,
) -> Answer raise {
  let person : @rows.Person = find(self.db, id)
  let option : @rows.Billable = find(
    self.db,
    option.bind(@web.cast_int).unwrap_or(0),
  )
  let args : Array[@db.Value] = [Integer(id), Integer(option.id)]
  let had = self.db.count(
    "SELECT count(*) FROM person_options WHERE person_id = ? AND option_id = ?",
    args,
  )
  self.db.exec(
    "DELETE FROM person_options WHERE person_id = ? AND option_id = ?", args,
  )
  let who = display_name(person.name)
  self.redirect(
    self.people_package_path(option.id),
    notice=if had == 0 {
      "no options removed from \{who}."
    } else {
      "option \{option.name} removed from \{who}."
    },
  )
}

///|
/// The professionals and the event's staff, to print or to check.
fn Site::staff(self : Site, page : Page, sort : String?) -> Page raise {
  let professionals = sorted_people(
    self.db,
    "WHERE people.type = 'Professional'",
    [],
    sort,
  )
  let staff : @rows.Studio = find(self.db, 0)
  let people = sorted_people(
    self.db,
    "WHERE people.studio_id = 0",
    [],
    Some("name"),
  )
  { ..page, font_size: Some(self.event().font_size), }.showing(
    people_staff(professionals, directory(self.db), staff.name, people),
  )
}

///|
/// Two amateurs who dance together.
priv struct AmateurCouple {
  lead : @rows.Person
  follow : @rows.Person
  heats : Int64
}

///|
fn Site::couples_page(self : Site, page : Page) -> Page raise {
  let rows = self.db.query(
    "SELECT entries.lead_id, entries.follow_id, entries.id FROM entries INNER JOIN people lead ON lead.id = entries.lead_id INNER JOIN people follow ON follow.id = entries.follow_id WHERE lead.type = 'Student' AND follow.type = 'Student' ORDER BY entries.lead_id, entries.id",
    [],
  )
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE type = 'Student'",
    [],
  )
  let people = by(people, p => p.id)
  let heats = Map::from_iter(
    self.db
    .query("SELECT entry_id, count(*) FROM heats GROUP BY 1", [])
    .iter()
    .map(r => (r[0].int().unwrap_or(0), r[1].int().unwrap_or(0))),
  )
  let couples : Map[(Int64, Int64), Int64] = Map([])
  for r in rows {
    if r is [Integer(lead), Integer(follow), Integer(entry), ..] {
      couples[(lead, follow)] = couples.get((lead, follow)).unwrap_or(0) +
        heats.get(entry).unwrap_or(0)
    }
  }
  let list : Array[AmateurCouple] = couples
    .iter()
    .filter_map(c => {
      match (people.get(c.0.0), people.get(c.0.1)) {
        (Some(lead), Some(follow)) => Some({ lead, follow, heats: c.1, })
        _ => None
      }
    })
    .to_array()
  let level = (p : @rows.Person) => p.level_id.unwrap_or(0)
  list.stable_sort_by((a, b) => level(a.lead).compare(level(b.lead)))
  page.showing(
    people_couples(
      self,
      page,
      list,
      directory(self.db),
      self.event().track_ages,
    ),
  )
}

///|
/// The level a couple dances at: the higher of the two.
fn AmateurCouple::level(self : AmateurCouple, all : Directory) -> String {
  let (a, b) = (
    self.lead.level_id.unwrap_or(0),
    self.follow.level_id.unwrap_or(0),
  )
  all.levels.get(if a > b { a } else { b }).unwrap_or("")
}

///|
fn AmateurCouple::age(self : AmateurCouple, all : Directory) -> String {
  let (a, b) = (self.lead.age_id.unwrap_or(0), self.follow.age_id.unwrap_or(0))
  all.ages.get(if a > b { a } else { b }).unwrap_or("")
}

///|
/// Those who lead in something other than a solo, and so need a number on their back.
const LEADERS = "SELECT e.lead_id FROM entries e JOIN heats h ON h.entry_id = e.id WHERE h.category <> 'Solo'"

///|
fn Site::backs_page(self : Site, page : Page) -> Page raise {
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE id IN (\{LEADERS}) OR back IS NOT NULL ORDER BY back, type, name",
    [],
  )
  let leads = Map::from_iter(
    self.db
    .query("SELECT DISTINCT lead_id FROM entries", [])
    .iter()
    .map(r => (r[0].int().unwrap_or(0), ())),
  )
  let first = kind => {
    self.db
    .value("SELECT min(back) FROM people WHERE type = ?", [@db.Text(kind)])
    .int()
  }
  page.showing(
    people_backs(
      self,
      page,
      people,
      leads,
      directory(self.db),
      first("Professional").unwrap_or(101),
      first("Student").unwrap_or(201),
    ),
  )
}

///|
/// Numbers every leader, by name: professionals from one number, everyone else from another.
fn Site::assign_backs(self : Site, params : @web.Params) -> Answer raise {
  let start = name => {
    params.get(name).map(n => @web.cast_int(n).unwrap_or(0)).unwrap_or(101)
  }
  let mut professional = start("pro_numbers")
  let mut student = start("student_numbers")
  let leaders : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE id IN (\{LEADERS}) ORDER BY name",
    [],
  )
  let numbered = leaders.map(p => {
    let back = if is_student(p) {
      student += 1
      student - 1
    } else {
      professional += 1
      professional - 1
    }
    (p, { ..p, back: Some(back), })
  })
  // None are changed if two would have the same number.
  let used = Map::from_iter(numbered.iter().map(n => (n.1.back, ())))
  if used.length() == numbered.length() {
    self.db.transaction(() => {
      self.db.exec(
        "UPDATE people SET back = NULL WHERE back IS NOT NULL AND id NOT IN (\{LEADERS})",
        [],
      )
      for n in numbered {
        ignore(@rows.update(self.db, n.0, n.1))
      }
    })
  }
  self.redirect(self.backs_path())
}

///|
/// Changes one of a judge's settings, and answers with what it is now, for the page's script.
fn Site::judge_answer(
  self : Site,
  id : Int64,
  change : (@rows.Judge) -> @rows.Judge,
  says : (@rows.Judge) -> (String, Json),
) -> Answer raise {
  let _ : @rows.Person = find(self.db, id)
  let (name, value) = says(self.change_judge(id, change))
  {
    response: @web.Response::json(
      Json::object(Map([(name, value)])).stringify(),
    ),
    broadcasts: [],
  }
}
