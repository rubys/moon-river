// What's exported: spreadsheets, as the data they're made from, lists as CSV, and the database.

///|
/// A line of CSV, as Ruby has it.
fn csv(fields : Array[String?]) -> String {
  let line = fields.map(field => {
    match field {
      None => ""
      Some("") => "\"\""
      Some(text) if text.iter().any(c => c is (',' | '"' | '\r' | '\n')) =>
        "\"\{text.replace_all(old="\"", new="\"\"")}\""
      Some(text) => text
    }
  })
  "\{line.join(",")}\n"
}

///|
fn csv_answer(lines : Array[String]) -> Answer {
  let response = @web.Response::text(lines.join(""))
  {
    response: {
      ..response,
      headers: [("Content-Type", "text/csv; charset=utf-8")],
    },
    broadcasts: [],
  }
}

///|
/// Everybody's name and studio.
fn Site::export_labels(self : Site) -> Answer raise {
  let rows = self.db.query(
    "SELECT p.name, s.name FROM studios s JOIN people p ON p.studio_id = s.id ORDER BY s.name, s.id, p.name, p.id",
    [],
  )
  let answer = csv_answer([
    csv([Some("Name"), Some("Studio")]),
    ..rows.map(r => csv([r[0].text().map(display_name), r[1].text()])),
  ])
  {
    ..answer,
    response: answer.response.with_header(
      "Content-Disposition", "attachment; filename=event.csv",
    ),
  }
}

///|
/// `Score#display_value`: "Technique: 4, Timing: 5" for what's scored in parts.
fn display_score(value : String) -> String {
  guard value.has_prefix("{") else { return value }
  let parts = @json.parse(value) catch { _ => return value }
  guard parts is Object(parts) else { return value }
  parts
  .to_array()
  .map(part => {
    let mark = match part.1 {
      String(text) => text
      Null => ""
      other => other.stringify()
    }
    "\{part.0}: \{mark}"
  })
  .join(", ")
}

///|
/// A judge's score for a heat, or for each of its dances: "1 / 3 / -", when the last has none yet.
fn exported_score(scores : Array[@rows.Score]) -> Json {
  let given : Map[Int64, String] = Map([])
  let mut last = 0L
  for score in scores {
    if score.value is Some(value) {
      let slot = score.slot.unwrap_or(1)
      given[slot] = display_score(value)
      if slot > last {
        last = slot
      }
    }
  }
  if last == 0 {
    return Json::null()
  }
  let shown = []
  for slot = 1L; slot <= last; slot = slot + 1 {
    shown.push(given.get(slot).unwrap_or("-"))
  }
  Json::string(shown.join(" / "))
}

///|
/// What both spreadsheets are made from.
priv struct Exported {
  event : @rows.Event
  dances : Map[Int64, String]
  /// By number, the leader's back number, and then as they were entered.
  heats : Array[Couple]
  judges : Array[@rows.Person]
  /// By judge, and then by heat: a category's are by its id, negated.
  scores : Map[Int64, Map[Int64, Array[@rows.Score]]]
}

///|
fn Site::exported(self : Site) -> Exported raise {
  let (heats, _) = couples(self.db, "1", [])
  heats.sort_by((a, b) => {
    let by_number = a.number().compare(b.number())
    let by_back = a.lead.back
      .unwrap_or(-1)
      .compare(b.lead.back.unwrap_or(-1))
    if by_number != 0 {
      by_number
    } else if by_back != 0 {
      by_back
    } else {
      a.heat.id.compare(b.heat.id)
    }
  })
  let scores : Map[Int64, Map[Int64, Array[@rows.Score]]] = Map([])
  let all : Array[@rows.Score] = @rows.select(self.db, "ORDER BY id", [])
  for score in all {
    scores
    .get_or_init(score.judge_id, () => Map([]))
    .get_or_init(score.heat_id.unwrap_or(0), () => [])
    .push(score)
  }
  {
    event: self.event(),
    dances: names_by_id(self.db, "SELECT id, name FROM dances", []),
    heats,
    judges: @rows.select(self.db, "WHERE type = 'Judge' ORDER BY name", []),
    scores,
  }
}

///|
/// The dancers as this event has them: leader and follower, or student and partner.
fn Exported::dancers(self : Exported, c : Couple) -> Array[(String, Json)] {
  if self.event.column_order == 1 {
    return [
      ("Lead", Json::string(c.lead.name)),
      ("Follow", Json::string(c.follow.name)),
    ]
  }
  let partner = if c.subject.id == c.lead.id { c.follow } else { c.lead }
  [("Partner", Json::string(partner.name))]
}

///|
/// The columns of a heat in both spreadsheets, by their headings.
fn Exported::about(self : Exported, c : Couple) -> Map[String, Json] {
  let about : Map[String, Json] = {
    "Number": Json::number(c.number()),
    "Heat": Json::number(c.number()),
    "Back #": json_int(c.lead.back),
    "Student": Json::string(c.subject.name),
    "Open or Closed": json_text(c.heat.category),
    "Dance": json_text(self.dances.get(c.heat.dance_id)),
    "Level": json_text(c.level.map(l => l.name)),
    "Category": Json::string(c.category(self.event)),
    "Studio": json_text(c.studio.map(s => s.name)),
  }
  for dancer in self.dancers(c) {
    about[dancer.0] = dancer.1
  }
  about
}

///|
fn picked(all : Map[String, Json], names : Array[String]) -> Map[String, Json] {
  Map::from_iter(
    names.iter().map(name => (name, all.get(name).unwrap_or(Json::null()))),
  )
}

///|
/// Everyone, and every heat with what each judge gave it.
fn Site::export_event(self : Site) -> Answer raise {
  let it = self.exported()
  let all = directory(self.db)
  let ages = names_by_id(self.db, "SELECT id, category FROM ages", [])
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "ORDER BY name, id",
    [],
  )
  let people = people.map(p => {
    let row : Map[String, Json] = {
      "Name": Json::string(p.name),
      "Type": json_text(p.type_),
      "Role": json_text(p.role),
      "Back #": json_int(p.back),
      "Level": json_text(p.level_id.bind(id => all.levels.get(id))),
    }
    if it.event.track_ages {
      row["Age"] = json_text(p.age_id.bind(id => ages.get(id)))
    }
    row["Studio"] = json_text(p.studio_id.bind(id => all.studios.get(id)))
    Json::object(row)
  })
  // By first names, unless two judges have the same.
  let firsts : Map[String, Int] = Map([])
  for judge in it.judges {
    let first = first_name(judge.name)
    firsts[first] = firsts.get(first).unwrap_or(0) + 1
  }
  let headings = it.judges.map(judge => {
    let first = first_name(judge.name)
    if firsts.get(first).unwrap_or(0) > 1 {
      display_name(judge.name)
    } else {
      first
    }
  })
  let columns = if it.event.column_order == 1 {
    [
      "Number", "Student", "Open or Closed", "Dance", "Back #", "Lead", "Follow",
      "Level", "Category", "Studio",
    ]
  } else {
    [
      "Number", "Student", "Partner", "Open or Closed", "Dance", "Back #", "Level",
      "Category", "Studio",
    ]
  }
  let heats = it.heats.map(c => {
    let row = picked(it.about(c), columns)
    for i, judge in it.judges {
      let given = it.scores.get(judge.id).bind(by => by.get(c.heat.id))
      row[headings[i]] = exported_score(given.unwrap_or([]))
    }
    Json::object(row)
  })
  let sheets : Json = {
    "Participants": Json::array(people),
    "Heats": Json::array(heats),
  }
  { response: @web.Response::json(sheets.stringify()), broadcasts: [], }
}

///|
/// A sheet for each judge, of what they scored.
fn Site::export_judges(self : Site) -> Answer raise {
  let it = self.exported()
  let all = directory(self.db)
  let categories = names_by_id(self.db, "SELECT id, name FROM categories", [])
  let columns = if it.event.column_order == 1 {
    [
      "Heat", "Back #", "Student", "Open or Closed", "Dance", "Lead", "Follow",
      "Category", "Level", "Studio", "Score",
    ]
  } else {
    [
      "Heat", "Back #", "Student", "Partner", "Open or Closed", "Dance", "Category",
      "Level", "Studio", "Score",
    ]
  }
  let students : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE id IN (SELECT person_id FROM scores WHERE heat_id < 0)",
    [],
  )
  let students = by(students, p => p.id)
  let sheets : Map[String, Json] = Map([])
  for judge in it.judges {
    let given = it.scores.get(judge.id).unwrap_or(Map([]))
    let rows = it.heats.filter_map(c => {
      given
      .get(c.heat.id)
      .map(scores => {
        let about = it.about(c)
        about["Score"] = exported_score(scores)
        Json::object(picked(about, columns))
      })
    })
    // For all that a student danced in a category.
    let whole = given
      .to_array()
      .filter(x => x.0 < 0)
      .map(x => x.1)
      .flatten()
    whole.sort_by((a, b) => a.id.compare(b.id))
    for score in whole {
      guard score.person_id.bind(id => students.get(id)) is Some(p) else {
        continue
      }
      let about : Map[String, Json] = {
        "Back #": json_int(p.back),
        "Student": Json::string(p.name),
        "Dance": json_text(score.heat_id.bind(id => categories.get(-id))),
        "Level": json_text(p.level_id.bind(id => all.levels.get(id))),
        "Studio": json_text(p.studio_id.bind(id => all.studios.get(id))),
        "Score": json_text(score.value.map(display_score)),
      }
      rows.push(Json::object(picked(about, columns)))
    }
    sheets[display_name(judge.name)] = Json::array(rows)
  }
  {
    response: @web.Response::json(Json::object(sheets).stringify()),
    broadcasts: [],
  }
}

///|
/// What judges wrote, for each student it's about.
fn Site::export_comments(self : Site) -> Answer raise {
  let rows = self.db.query(
    (
      #|SELECT h.number, d.name, l.name, f.name, ls.name, j.name, c.comments, l.type, f.type, fs.name
      #|FROM scores c JOIN people j ON j.id = c.judge_id JOIN heats h ON h.id = c.heat_id JOIN dances d ON d.id = h.dance_id
      #|JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id
      #|LEFT JOIN studios ls ON ls.id = l.studio_id LEFT JOIN studios fs ON fs.id = f.studio_id
      #|WHERE c.comments IS NOT NULL
    ),
    [],
  )
  let list : Array[(Double, Array[String?])] = []
  for r in rows {
    let text = i => r[i].text()
    let number = match r[0] {
      Integer(n) => n.to_double()
      Real(n) => n
      _ => 0
    }
    let shown = Some(number_text(number))
    if text(7) == Some("Student") {
      list.push(
        (number, [shown, text(1), text(2), text(3), text(4), text(5), text(6)]),
      )
    }
    if text(8) == Some("Student") {
      list.push(
        (number, [shown, text(1), text(3), text(2), text(9), text(5), text(6)]),
      )
    }
  }
  // On all that a student danced in a category.
  for
    r in self.db.query(
      "SELECT k.name, p.name, s.name, j.name, c.comments FROM scores c JOIN people j ON j.id = c.judge_id LEFT JOIN categories k ON k.id = -c.heat_id LEFT JOIN people p ON p.id = c.person_id LEFT JOIN studios s ON s.id = p.studio_id WHERE c.heat_id < 0 AND c.comments IS NOT NULL",
      [],
    ) {
    let text = i => r[i].text()
    list.push((0, [None, text(0), text(1), None, text(2), text(3), text(4)]))
  }
  list.sort_by((a, b) => {
    let mut order = a.0.compare(b.0)
    for i = 1; order == 0 && i < 7; i = i + 1 {
      order = a.1[i]
        .unwrap_or("")
        .lexical_compare(b.1[i].unwrap_or(""))
    }
    order
  })
  let headings = ["Heat", "Dance", "Student", "Partner", "Studio", "Judge", "Comments"]
  csv_answer([
    csv(headings.map(heading => Some(heading))),
    ..list.map(row => csv(row.1)),
  ])
}

///|
/// The whole database, as the SQL that makes another: `sqlite3 event.sqlite3 .dump`.
fn Site::export_database(self : Site) -> Answer raise {
  let quoted = (name : String) => {
    "\"\{name.replace_all(old="\"", new="\"\"")}\""
  }
  let out = StringBuilder()
  out.write_string("PRAGMA foreign_keys=OFF;\nBEGIN TRANSACTION;\n")
  for
    r in self.db.query(
      "SELECT name, sql FROM sqlite_schema WHERE type = 'table' AND sql IS NOT NULL ORDER BY name = 'sqlite_sequence', rowid",
      [],
    ) {
    let name = r[0].text().unwrap_or("")
    if name == "sqlite_sequence" {
      out.write_string("DELETE FROM sqlite_sequence;\n")
    } else if name.has_prefix("sqlite_") {
      continue
    } else {
      out.write_string("\{r[1].text().unwrap_or("")};\n")
    }
    let columns = self.db
      .query("SELECT name FROM pragma_table_info(?)", [Text(name)])
      .map(c => {
        // Read back from a file, a carriage return at the end of a line would be lost.
        "replace(quote(\{quoted(c[0].text().unwrap_or(""))}), char(13), '''||char(13)||''')"
      })
    for
      row in self.db.query(
        "SELECT \{columns.join(" || ',' || ")} FROM \{quoted(name)}",
        [],
      ) {
      out.write_string(
        "INSERT INTO \{quoted(name)} VALUES(\{row[0].text().unwrap_or("")});\n",
      )
    }
  }
  for
    r in self.db.query(
      "SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL AND type IN ('index', 'trigger', 'view') ORDER BY type COLLATE NOCASE DESC, rowid",
      [],
    ) {
    out.write_string("\{r[0].text().unwrap_or("")};\n")
  }
  out.write_string("COMMIT;\n")
  { response: @web.Response::text(out.to_string()), broadcasts: [], }
}
