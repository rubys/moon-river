// The event in numbers: who's coming, what they've chosen, and how much each studio dances.

///|
/// How many there are of something, and the page that lists them.
priv struct Counted {
  name : String
  path : String
  count : Int64
}

///|
priv struct Summary {
  /// Each type of person, and the roles they dance.
  people : Array[(Counted, Array[Counted])]
  packages : Array[(String, Array[Counted])]
  options : Array[Counted]
  questions : Bool
  /// Students by level and by age.
  levels : Array[Counted]
  ages : Array[Counted]
  /// Studios by how many heats they're in, the most first.
  studios : Array[(String, Int64)]
  track_ages : Bool
  multis : Bool
  pro_heats : Bool
}

///|
/// A value in an address, after its question mark.
fn in_query(text : String) -> String {
  @web.percent(text).replace_all(old="%20", new="+")
}

///|
fn Site::summary(self : Site, page : Page) -> Page raise {
  let event = self.event()
  let people = "\{self.root}/people"
  let counted = (sql : String, path : (String) -> String) => {
    self.db
    .query(sql, [])
    .map(r => {
      let path = path(in_query(r[0].text().unwrap_or("")))
      {
        // As a link without a name is shown: by its address.
        name: match r[1].text() {
          Some(name) => name
          None => path
        },
        path,
        count: r[2].int().unwrap_or(0),
      }
    })
  }
  let types = counted(
    "SELECT type, type, count(*) FROM people WHERE id <> 0 GROUP BY type ORDER BY type",
    type_ => "\{people}?type=\{type_}",
  )
  let people_by_type = []
  for type_ in types {
    let roles = self.db
      .query(
        "SELECT role, count(*) FROM people WHERE id <> 0 AND type = ? GROUP BY role ORDER BY coalesce(role, '')",
        [Text(type_.name)],
      )
      .map(r => {
        let role = r[0].text()
        let path = match role {
          Some(role) =>
            "\{people}?role=\{in_query(role)}&type=\{in_query(type_.name)}"
          None => "\{people}?type=\{in_query(type_.name)}"
        }
        { name: role.unwrap_or(path), path, count: r[1].int().unwrap_or(0), }
      })
    people_by_type.push((type_, roles))
  }
  let packages : Array[(String, Array[Counted])] = []
  for
    r in self.db.query(
      "SELECT b.id, b.name, b.type, (SELECT count(*) FROM people WHERE package_id = b.id AND id <> 0) FROM billables b WHERE b.type <> 'Option' ORDER BY b.\"order\"",
      [],
    ) {
    let type_ = r[2].text().unwrap_or("")
    let of = match packages.iter().find_first(p => p.0 == type_) {
      Some((_, of)) => of
      None => {
        let of = []
        packages.push((type_, of))
        of
      }
    }
    if r[3].int() is Some(count) && count > 0 {
      of.push({
        name: r[1].text().unwrap_or(""),
        path: self.people_package_path(r[0].int().unwrap_or(0)),
        count,
      })
    }
  }
  // Someone whose package has an option has it once, though it may also be written down for them, with their table.
  let options = counted(
    "SELECT b.id, b.name, (SELECT count(*) FROM people p WHERE p.id <> 0 AND (EXISTS (SELECT 1 FROM person_options o WHERE o.person_id = p.id AND o.option_id = b.id) OR EXISTS (SELECT 1 FROM package_includes i JOIN billables k ON k.id = i.package_id WHERE i.package_id = p.package_id AND i.option_id = b.id AND k.type <> 'Option'))) FROM billables b WHERE b.type = 'Option' ORDER BY b.\"order\"",
    id => "\{people}/package/\{id}",
  ).filter(o => o.count > 0)
  // A student without a level counts with the first.
  let levels = counted(
    "SELECT l.id, l.name, count(*) FROM people p JOIN levels l ON l.id = coalesce(p.level_id, (SELECT min(id) FROM levels)) WHERE p.type = 'Student' AND p.id <> 0 GROUP BY l.id ORDER BY l.id",
    id => "\{people}?level=\{id}",
  )
  let ages = counted(
    "SELECT a.id, coalesce(a.category, '') || ' (' || coalesce(a.description, '') || ')', count(*) FROM people p JOIN ages a ON a.id = p.age_id WHERE p.type = 'Student' AND p.id <> 0 GROUP BY a.id ORDER BY a.id",
    id => "\{people}?age=\{id}",
  )
  // A heat is its student's studio's: the follower's if the leader's a professional, or nobody. A formation is that of
  // the first student in it.
  let studios = self.db
    .query(
      "SELECT s.name, count(*) FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id JOIN studios s ON s.id = CASE WHEN l.type = 'Professional' THEN f.studio_id WHEN l.id <> 0 THEN l.studio_id WHEN f.id <> 0 THEN f.studio_id ELSE (SELECT p.studio_id FROM formations m JOIN solos o ON o.id = m.solo_id JOIN people p ON p.id = m.person_id WHERE o.heat_id = (SELECT min(id) FROM heats WHERE entry_id = e.id) ORDER BY p.type IS NOT 'Student', m.id LIMIT 1) END GROUP BY s.name ORDER BY count(*) DESC, s.name",
      [],
    )
    .map(r => (r[0].text().unwrap_or(""), r[1].int().unwrap_or(0)))
  page.showing(
    summary_page(self, {
      people: people_by_type,
      packages: packages.filter(p => !p.1.is_empty()),
      options,
      questions: self.db.count("SELECT count(*) FROM questions", []) > 0,
      levels,
      ages,
      studios,
      track_ages: event.track_ages,
      multis: self.db.count(
        "SELECT count(*) FROM dances WHERE multi_category_id IS NOT NULL",
        [],
      ) >
      0,
      pro_heats: event.pro_heats,
    }),
  )
}
