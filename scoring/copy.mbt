///|
let schema : Array[String] = [
  "CREATE TABLE IF NOT EXISTS judges (id integer PRIMARY KEY AUTOINCREMENT NOT NULL, person_id integer NOT NULL, sort varchar, show_assignments varchar DEFAULT 'first' NOT NULL, updated_at varchar)",
  "CREATE TABLE IF NOT EXISTS scores (id integer PRIMARY KEY AUTOINCREMENT NOT NULL, judge_id integer NOT NULL, heat_id integer, slot integer, person_id integer, value varchar, good varchar, bad varchar, comments varchar, created_at varchar, updated_at varchar)",
]

///|
pub fn Store::create_schema(self : Store) -> Unit raise @db.SqlError {
  for s in schema {
    self.exec(s, [])
  }
}

///|
#derive(ToJson, FromJson)
pub(all) struct Snapshot {
  judges : Array[Array[String?]]
  scores : Array[Array[String?]]
  sequence : Array[Array[String?]]
}

///|
const JUDGE_COLS = "id, person_id, sort, show_assignments, updated_at"

///|
const SCORE_COLS = "id, judge_id, heat_id, slot, person_id, value, good, bad, comments, created_at, updated_at"

///|
fn Store::as_text_rows(
  self : Store,
  sql : String,
) -> Array[Array[String?]] raise @db.SqlError {
  self
  .query(sql, [])
  .map(r => {
    r.map(v => {
      match v {
        Null => None
        Integer(n) => Some(n.to_string())
        Real(x) => Some(x.to_string())
        Text(s) => Some(s)
      }
    })
  })
}

///|
/// The judge's copy, as JSON. Columns are named, so a new one stays here until it's added.
pub fn Store::snapshot(self : Store) -> String raise @db.SqlError {
  let s : Snapshot = {
    judges: self.as_text_rows("SELECT \{JUDGE_COLS} FROM judges ORDER BY id"),
    scores: self.as_text_rows("SELECT \{SCORE_COLS} FROM scores ORDER BY id"),
    sequence: self.as_text_rows("SELECT name, seq FROM sqlite_sequence"),
  }
  Json(s).stringify()
}

///|
/// Loads a snapshot into an empty database, and keeps the judge's rows as they came.
pub fn Store::load(self : Store, text : String, judge : Int64) -> Unit raise {
  let s : Snapshot = @json.from_json(@json.parse(text))
  self.create_schema()
  // SQLite's column types turn the text of a number back into an integer.
  let insert = (table, cols, rows : Array[Array[String?]]) => {
    for r in rows {
      let holes = Array::make(r.length(), "?").join(", ")
      self.exec(
        "INSERT INTO \{table} (\{cols}) VALUES (\{holes})",
        r.map(@db.opt_text),
      )
    }
  }
  insert("judges", JUDGE_COLS, s.judges)
  insert("scores", SCORE_COLS, s.scores)
  self.exec("DELETE FROM sqlite_sequence", [])
  for r in s.sequence {
    self.exec(
      "INSERT INTO sqlite_sequence (name, seq) VALUES (?, CAST(? AS integer))",
      r.map(@db.opt_text),
    )
  }
  self.exec(
    "CREATE TABLE offline_base_scores AS SELECT id, updated_at, heat_id, slot, person_id, value, good, bad, comments FROM scores WHERE judge_id = \{judge}",
    [],
  )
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
}

///|
pub fn read_changes(text : String) -> OfflineChanges raise {
  @json.from_json(@json.parse(text))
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
    self.exec(
      "UPDATE judges SET sort = ?, show_assignments = ?, updated_at = ? WHERE person_id = ?",
      [
        @db.opt_text(s.sort),
        @db.opt_text(s.show_assignments),
        Text((self.db.now)()),
        @db.int(judge),
      ],
    )
  }
}
