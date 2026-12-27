///|
let schema : Array[String] = [
  "CREATE TABLE IF NOT EXISTS judges (id integer PRIMARY KEY AUTOINCREMENT NOT NULL, person_id integer NOT NULL, sort varchar, show_assignments varchar DEFAULT 'first' NOT NULL, created_at varchar, updated_at varchar)",
  "CREATE TABLE IF NOT EXISTS scores (id integer PRIMARY KEY AUTOINCREMENT NOT NULL, judge_id integer NOT NULL, heat_id integer, slot integer, person_id integer, value varchar, good varchar, bad varchar, comments varchar, created_at varchar, updated_at varchar)",
]

///|
pub fn Store::create_schema(self : Store) -> Unit raise @db.SqlError {
  for s in schema {
    self.exec(s, [])
  }
}

///|
/// Text as JSON.
fn quoted(text : String) -> String {
  Json::string(text).stringify()
}

///|
fn write_value(out : StringBuilder, v : @db.Value) -> Unit {
  out.write_string(
    match v {
      Null => "null"
      Integer(n) => n.to_string()
      // 12.0 and not 12, as Rails writes it
      Real(x) if x == x.floor() && x.abs() < 1.0e15 => "\{x.to_int64()}.0"
      Real(x) => x.to_string()
      Text(s) => quoted(s)
    },
  )
}

///|
fn write_list(out : StringBuilder, items : Array[String]) -> Unit {
  out..write_string("[")..write_string(items.join(",")).write_string("]")
}

///|
/// The judge's copy, as JSON: each shared table's schema and rows, their indexes, and where their
/// ids have got to, so that the copy numbers new rows as the server would.
pub fn Store::snapshot(self : Store) -> String raise @db.SqlError {
  self.exec("BEGIN", [])
  defer (self.exec("COMMIT", []) catch { _ => () })
  let wanted = Map::from_array(shared)
  let kept = (kind : String) => {
    self
    .query(
      "SELECT tbl_name, sql FROM sqlite_master WHERE sql IS NOT NULL AND type = ? ORDER BY rowid",
      [Text(kind)],
    )
    .filter_map(r => {
      match r {
        [Text(table), Text(sql)] if wanted.contains(table) => Some((table, sql))
        _ => None
      }
    })
  }
  let out = StringBuilder()
  out.write_string("{\"tables\":[")
  for i, t in kept("table") {
    let (table, sql) = t
    let columns = self
      .query("SELECT name FROM pragma_table_info(?) ORDER BY cid", [Text(table)])
      .filter_map(r => r[0].text())
      .filter(c => wanted.get(table) is Some(names) && names.contains(c))
    if i > 0 {
      out.write_string(",")
    }
    out
    ..write_string("{\"name\":")
    ..write_string(quoted(table))
    ..write_string(",\"schema\":")
    ..write_string(quoted(sql))
    .write_string(",\"columns\":")
    write_list(out, columns.map(quoted))
    out.write_string(",\"rows\":[")
    let names = columns.map(c => "\"\{c}\"").join(", ")
    for
      n, row in self.query("SELECT \{names} FROM \"\{table}\" ORDER BY rowid", []) {
      out.write_string(if n > 0 { ",[" } else { "[" })
      for k, v in row {
        if k > 0 {
          out.write_string(",")
        }
        write_value(out, v)
      }
      out.write_string("]")
    }
    out.write_string("]}")
  }
  out.write_string("],\"indexes\":")
  write_list(out, kept("index").map(t => quoted(t.1)))
  out.write_string(",\"sequence\":")
  write_list(
    out,
    self
    .query("SELECT name, seq FROM sqlite_sequence ORDER BY name", [])
    .filter_map(r => {
      match r {
        [Text(table), Integer(n)] if wanted.contains(table) =>
          Some("[\{quoted(table)},\{n}]")
        _ => None
      }
    }),
  )
  out.write_string("}")
  out.to_string()
}

///|
/// The server's copy isn't one.
pub(all) suberror BadCopy {
  BadCopy(String)
}

///|
fn value_of(json : Json) -> @db.Value raise BadCopy {
  match json {
    Null => Null
    String(s) => Text(s)
    Number(x, ..) =>
      if x == x.floor() && x.abs() < 1.0e15 {
        Integer(x.to_int64())
      } else {
        Real(x)
      }
    _ => raise BadCopy("a value that isn't text, a number or null")
  }
}

///|
/// How many rows go in with one statement.
const TOGETHER = 50

///|
/// Loads a snapshot into an empty database, and keeps the judge's rows as they came.
pub fn Store::load(self : Store, text : String, judge : Int64) -> Unit raise {
  guard @json.parse(text)
    is {
      "tables": Array(tables),
      "indexes": Array(indexes),
      "sequence": Array(sequence),
      ..
    } else {
    raise BadCopy("the tables are missing")
  }
  self.exec("BEGIN", [])
  errdefer (self.exec("ROLLBACK", []) catch { _ => () })
  for table in tables {
    guard table
      is {
        "name": String(name),
        "schema": String(schema),
        "columns": Array(columns),
        "rows": Array(rows),
        ..
      } else {
      raise BadCopy("a table isn't whole")
    }
    self.exec(schema, [])
    let names = columns.map(c => {
      guard c is String(c) else { raise BadCopy("a column without a name") }
      "\"\{c}\""
    })
    let holes = "(\{Array::make(names.length(), "?").join(", ")})"
    let into = "INSERT INTO \"\{name}\" (\{names.join(", ")}) VALUES "
    for part in rows.chunks(TOGETHER) {
      let values = []
      for row in part {
        guard row is Array(row) && row.length() == names.length() else {
          raise BadCopy("a row of \{name} isn't whole")
        }
        for v in row {
          values.push(value_of(v))
        }
      }
      self.exec(
        "\{into}\{Array::make(part.length(), holes).join(", ")}",
        values,
      )
    }
  }
  for sql in indexes {
    if sql is String(sql) {
      self.exec(sql, [])
    }
  }
  self.exec("DELETE FROM sqlite_sequence", [])
  for r in sequence {
    if r is Array([String(name), Number(n, ..)]) {
      self.exec("INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)", [
        Text(name),
        Integer(n.to_int64()),
      ])
    }
  }
  self.exec(
    "CREATE TABLE offline_base_scores AS SELECT id, updated_at, heat_id, slot, person_id, value, good, bad, comments FROM scores WHERE judge_id = \{judge}",
    [],
  )
  // Without it, finding what changed compares every score with every other.
  self.exec("CREATE UNIQUE INDEX offline_base_id ON offline_base_scores (id)", [])
  self.exec(
    "CREATE TABLE offline_base_judge AS SELECT id, sort, show_assignments FROM judges WHERE person_id = \{judge}",
    [],
  )
  self.exec(
    "CREATE TABLE offline_again (id integer PRIMARY KEY, sent integer NOT NULL)",
    [],
  )
  self.exec("CREATE TABLE offline_judge AS SELECT \{judge} AS person_id", [])
  self.exec(
    "CREATE TABLE offline_sent_scores AS SELECT \{KEPT} FROM offline_base_scores",
    [],
  )
  self.exec(
    "CREATE TABLE offline_sent_judge AS SELECT sort, show_assignments FROM offline_base_judge",
    [],
  )
  self.exec("COMMIT", [])
}

///|
pub fn read_changes(text : String) -> OfflineChanges raise {
  changes_of(@json.parse(text))
}

///|
/// Changes as showcase writes them. Either list, or the settings, can be left out.
pub fn changes_of(body : Json) -> OfflineChanges raise {
  let fields = (json : Json) => {
    guard json is Object(fields) else { raise BadCopy("a change isn't whole") }
    fields
  }
  let whole = fields(body)
  let list = (name : String) => {
    match whole.get(name) {
      Some(Array(list)) => list
      _ => []
    }
  }
  let text = (of : Map[String, Json], name : String) => {
    if of.get(name) is Some(String(s)) {
      Some(s)
    } else {
      None
    }
  }
  let number = (of : Map[String, Json], name : String) => {
    if of.get(name) is Some(Number(n, ..)) {
      Some(n.to_int64())
    } else {
      None
    }
  }
  {
    scores: list("scores").map(json => {
      let c = fields(json)
      {
        id: number(c, "id"),
        local_id: number(c, "local_id"),
        base_updated_at: text(c, "base_updated_at"),
        heat_id: number(c, "heat_id"),
        slot: number(c, "slot"),
        person_id: number(c, "person_id"),
        value: text(c, "value"),
        good: text(c, "good"),
        bad: text(c, "bad"),
        comments: text(c, "comments"),
      }
    }),
    cleared: list("cleared").map(json => {
      let c = fields(json)
      guard number(c, "id") is Some(id) else {
        raise BadCopy("a cleared score without an id")
      }
      { id, base_updated_at: text(c, "base_updated_at"), }
    }),
    settings: match whole.get("settings") {
      Some(Object(s)) =>
        Some({
          sort: text(s, "sort"),
          show_assignments: text(s, "show_assignments"),
        })
      _ => None
    },
  }
}

///|
/// As showcase reads them.
pub impl ToJson for OfflineChanges with fn to_json(self) {
  let text = (s : String?) => {
    s.map(s => Json::string(s)).unwrap_or(Json::null())
  }
  let number = (n : Int64?) => {
    n.map(n => Json::number(n.to_double())).unwrap_or(Json::null())
  }
  {
    "scores": Json::array(
      self.scores.map(c => {
        let json : Json = {
          "id": number(c.id),
          "local_id": number(c.local_id),
          "base_updated_at": text(c.base_updated_at),
          "heat_id": number(c.heat_id),
          "slot": number(c.slot),
          "person_id": number(c.person_id),
          "value": text(c.value),
          "good": text(c.good),
          "bad": text(c.bad),
          "comments": text(c.comments),
        }
        json
      }),
    ),
    "cleared": Json::array(
      self.cleared.map(c => {
        let json : Json = {
          "id": number(Some(c.id)),
          "base_updated_at": text(c.base_updated_at),
        }
        json
      }),
    ),
    "settings": match self.settings {
      None => Json::null()
      Some(s) => {
        let json : Json = {
          "sort": text(s.sort),
          "show_assignments": text(s.show_assignments),
        }
        json
      }
    },
  }
}

///|
/// The judge's scores as they stand, to compare with later.
fn Store::kept(
  self : Store,
  table : String,
) -> Array[Array[@db.Value]] raise @db.SqlError {
  let of = if table == "scores" {
    "scores WHERE judge_id = (SELECT person_id FROM offline_judge)"
  } else {
    table
  }
  self.query("SELECT \{KEPT} FROM \{of} ORDER BY id", [])
}

///|
const KEPT = "id, heat_id, slot, person_id, value, good, bad, comments"

///|
/// Remembers the judge's scores and settings as they are now, just before they're sent. What the
/// judge does after that is told apart from what was sent, which may have landed even if no answer
/// comes back.
pub fn Store::mark_sent(self : Store) -> Unit raise @db.SqlError {
  self.set_sent(self)
  self.exec("UPDATE offline_again SET sent = 1", [])
}

///|
fn Store::set_sent(self : Store, from : Store) -> Unit raise @db.SqlError {
  let rows = from.kept("scores")
  let settings = from.query(
    "SELECT sort, show_assignments FROM judges WHERE person_id = (SELECT person_id FROM offline_judge) ORDER BY id LIMIT 1",
    [],
  )
  self.exec("DELETE FROM offline_sent_scores", [])
  self.exec("DELETE FROM offline_sent_judge", [])
  for r in rows {
    self.exec(
      "INSERT INTO offline_sent_scores (\{KEPT}) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
      r,
    )
  }
  for r in settings {
    self.exec(
      "INSERT INTO offline_sent_judge (sort, show_assignments) VALUES (?, ?)", r,
    )
  }
}

///|
/// Starts a judge's copy again as it was left: the server's `snapshot`, what the judge has changed
/// since, and what was last sent without an answer. `scratch` is another empty database.
pub fn Store::pick_up(
  self : Store,
  scratch : Store,
  judge : Int64,
  snapshot : String,
  changes : String,
  sent : String,
) -> Unit raise {
  self.load(snapshot, judge)
  if sent != "" {
    scratch.load(snapshot, judge)
    ignore(scratch.apply_offline_changes(judge, read_changes(sent)))
    self.set_sent(scratch)
  }
  if changes != "" {
    ignore(self.apply_offline_changes(judge, read_changes(changes)))
  }
}

///|
/// Brings what the judge did since `mark_sent` from `old`, their copy until now, to this one, which
/// is fresh from the server and has what was sent.
pub fn Store::take_over(
  self : Store,
  old : Store,
  judge : Int64,
) -> Unit raise @db.SqlError {
  let known : Map[Int64, Unit] = Map([])
  for r in old.query("SELECT id FROM offline_base_scores", []) {
    if r is [Integer(id)] {
      known[id] = ()
    }
  }
  let sent : Map[Int64, Array[@db.Value]] = Map([])
  for r in old.kept("offline_sent_scores") {
    if r is [Integer(id), ..] {
      sent[id] = r
    }
  }
  let key = (r : Array[@db.Value]) => {
    (
      { heat_id: r[1].int(), slot: r[2].int(), person_id: r[3].int(), } :
      ScoreKey)
  }
  // A score the server had keeps its id there. One made here may have been given another.
  let here = (id, r) => {
    if known.contains(id) {
      self.held("WHERE id = ? AND judge_id = ?", [@db.int(id), @db.int(judge)])
    } else {
      self.held_by_key(judge, key(r))
    }
  }
  let again : Map[Int64, Unit] = Map([])
  for r in old.query("SELECT id FROM offline_again WHERE sent = 0", []) {
    if r is [Integer(id)] {
      again[id] = ()
    }
  }
  let now = old.kept("scores")
  let still : Map[Int64, Unit] = Map([])
  for r in now {
    if r is [Integer(id), ..] {
      still[id] = ()
    }
  }
  for id, r in sent {
    if !still.contains(id) && here(id, r) is Some(h) {
      self.destroy_score(h.id)
    }
  }
  for r in now {
    guard r is [Integer(id), ..] else { continue }
    let was = sent.get(id)
    if was == Some(r) && !again.contains(id) {
      continue
    }
    let values : ScoreValues = {
      value: r[4].text(),
      good: r[5].text(),
      bad: r[6].text(),
      comments: r[7].text(),
    }
    match here(id, was.unwrap_or(r)) {
      Some(h) =>
        if h.key == key(r) {
          self.give(h, values)
        } else {
          self.save_score(h.id, key(r), values)
        }
      None => self.create_score(None, judge, key(r), values)
    }
  }
  let settings = old.judge_settings(
    "judges",
    "WHERE person_id = \{judge} ORDER BY id LIMIT 1",
  )
  if settings is Some(s) &&
    settings != old.judge_settings("offline_sent_judge", "") {
    self.set_judge(judge, s)
  }
}
