///|
/// A judge's scores and settings: showcase's `scores` and `judges` tables, on the server or in the
/// judge's browser.
pub(all) struct Store {
  db : @db.Db
}

///|
pub fn Store::query(
  self : Store,
  sql : String,
  args : Array[@db.Value],
) -> Array[Array[@db.Value]] raise @db.SqlError {
  self.db.query(sql, args)
}

///|
pub fn Store::exec(
  self : Store,
  sql : String,
  args : Array[@db.Value],
) -> Unit raise @db.SqlError {
  self.db.exec(sql, args)
}

///|
#derive(Eq, Debug)
pub(all) struct ScoreKey {
  heat_id : Int64?
  slot : Int64?
  person_id : Int64?
}

///|
#derive(Eq, Debug)
pub(all) struct ScoreValues {
  value : String?
  good : String?
  bad : String?
  comments : String?
}

///|
/// A score of the judge's as they left it: one from the server, by `id`, or a new one, which
/// carries the id it has in the judge's copy as `local_id`.
#derive(Eq, Debug)
pub(all) struct ScoreChange {
  id : Int64?
  local_id : Int64?
  base_updated_at : String?
  heat_id : Int64?
  slot : Int64?
  person_id : Int64?
  value : String?
  good : String?
  bad : String?
  comments : String?
}

///|
#derive(Eq, Debug)
pub(all) struct ClearedScore {
  id : Int64
  base_updated_at : String?
}

///|
#derive(Eq, Debug)
pub(all) struct JudgeSettings {
  sort : String?
  show_assignments : String?
}

///|
#derive(Eq, Debug)
pub(all) struct OfflineChanges {
  scores : Array[ScoreChange]
  cleared : Array[ClearedScore]
  settings : JudgeSettings?
}

///|
#derive(Eq, Debug)
pub(all) enum Reason {
  Changed
  Deleted
}

///|
#derive(Eq, Debug)
pub(all) struct Conflict {
  id : Int64
  reason : Reason
}

///|
#derive(Eq, Debug)
pub(all) struct Applied {
  count : Int32
  conflicts : Array[Conflict]
  /// Whether a score with anything in it was saved or cleared, which open pages are told of.
  told : Bool
}

///|
pub(all) struct Held {
  id : Int64
  updated_at : String
  key : ScoreKey
  values : ScoreValues
}

///|
const HELD = "SELECT id, updated_at, heat_id, slot, person_id, value, good, bad, comments FROM scores"

///|
pub fn Store::held(
  self : Store,
  tail : String,
  args : Array[@db.Value],
) -> Held? raise @db.SqlError {
  match self.query("\{HELD} \{tail}", args) {
    [[Integer(id), @db.Text(updated_at), heat, slot, person, v, g, b, c], ..] =>
      Some({
        id,
        updated_at,
        key: { heat_id: heat.int(), slot: slot.int(), person_id: person.int(), },
        values: {
          value: v.text(),
          good: g.text(),
          bad: b.text(),
          comments: c.text(),
        },
      })
    _ => None
  }
}

///|
pub fn Store::held_by_key(
  self : Store,
  judge : Int64,
  key : ScoreKey,
) -> Held? raise @db.SqlError {
  self.held(
    "WHERE judge_id = ? AND heat_id IS ? AND slot IS ? AND person_id IS ? ORDER BY id LIMIT 1",
    [
      @db.int(judge),
      @db.opt_int(key.heat_id),
      @db.opt_int(key.slot),
      @db.opt_int(key.person_id),
    ],
  )
}

///|
pub fn Store::create_score(
  self : Store,
  id : Int64?,
  judge : Int64,
  key : ScoreKey,
  v : ScoreValues,
) -> Unit raise @db.SqlError {
  let now = (self.db.now)()
  self.exec(
    "INSERT INTO scores (id, judge_id, heat_id, slot, person_id, value, good, bad, comments, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    [
      @db.opt_int(id),
      @db.int(judge),
      @db.opt_int(key.heat_id),
      @db.opt_int(key.slot),
      @db.opt_int(key.person_id),
      @db.opt_text(v.value),
      @db.opt_text(v.good),
      @db.opt_text(v.bad),
      @db.opt_text(v.comments),
      @db.Text(now),
      @db.Text(now),
    ],
  )
}

///|
pub fn Store::save_score(
  self : Store,
  id : Int64,
  key : ScoreKey,
  v : ScoreValues,
) -> Unit raise @db.SqlError {
  self.exec(
    "UPDATE scores SET heat_id = ?, slot = ?, person_id = ?, value = ?, good = ?, bad = ?, comments = ?, updated_at = ? WHERE id = ?",
    [
      @db.opt_int(key.heat_id),
      @db.opt_int(key.slot),
      @db.opt_int(key.person_id),
      @db.opt_text(v.value),
      @db.opt_text(v.good),
      @db.opt_text(v.bad),
      @db.opt_text(v.comments),
      @db.Text((self.db.now)()),
      @db.int(id),
    ],
  )
}

///|
/// Gives a score the judge's values. If it had them already nothing changes here, but a judge's copy
/// remembers that they were given again, and sends them: somebody may have changed or deleted the
/// score on the server.
pub fn Store::give(
  self : Store,
  h : Held,
  v : ScoreValues,
) -> Unit raise @db.SqlError {
  if h.values != v {
    self.save_score(h.id, h.key, v)
  } else if self.is_copy() {
    self.exec("INSERT OR REPLACE INTO offline_again (id, sent) VALUES (?, 0)", [
      @db.int(h.id),
    ])
  }
}

///|
/// Whether this is a judge's copy, and not the server's database.
fn Store::is_copy(self : Store) -> Bool raise @db.SqlError {
  self.db.count(
    "SELECT count(*) FROM sqlite_master WHERE name = 'offline_again'",
    [],
  ) >
  0
}

///|
pub fn Store::destroy_score(
  self : Store,
  id : Int64,
) -> Unit raise @db.SqlError {
  self.exec("DELETE FROM scores WHERE id = ?", [@db.int(id)])
}

///|
pub fn Store::judge_settings(
  self : Store,
  table : String,
  tail : String,
) -> JudgeSettings? raise @db.SqlError {
  match self.query("SELECT sort, show_assignments FROM \{table} \{tail}", []) {
    [[sort, show], ..] =>
      Some({ sort: sort.text(), show_assignments: show.text(), })
    _ => None
  }
}

///|
/// What the judge has changed, or given again, since the copy was loaded.
pub fn Store::offline_changes(
  self : Store,
  judge : Int64,
) -> OfflineChanges raise @db.SqlError {
  let scores = self
    .query(
      "SELECT b.id AS id, s.id AS local_id, b.updated_at AS base_updated_at, s.heat_id, s.slot, s.person_id, s.value, s.good, s.bad, s.comments FROM scores s LEFT JOIN offline_base_scores b ON b.id = s.id WHERE s.judge_id = ? AND (b.id IS NULL OR s.heat_id IS NOT b.heat_id OR s.slot IS NOT b.slot OR s.person_id IS NOT b.person_id OR s.value IS NOT b.value OR s.good IS NOT b.good OR s.bad IS NOT b.bad OR s.comments IS NOT b.comments OR s.id IN (SELECT id FROM offline_again)) ORDER BY s.id",
      [@db.int(judge)],
    )
    .map(r => {
      id: r[0].int(),
      local_id: r[1].int(),
      base_updated_at: r[2].text(),
      heat_id: r[3].int(),
      slot: r[4].int(),
      person_id: r[5].int(),
      value: r[6].text(),
      good: r[7].text(),
      bad: r[8].text(),
      comments: r[9].text(),
    })
  let cleared = []
  for
    r in self.query(
      "SELECT b.id, b.updated_at FROM offline_base_scores b LEFT JOIN scores s ON s.id = b.id AND s.judge_id = ? WHERE s.id IS NULL ORDER BY b.id",
      [@db.int(judge)],
    ) {
    if r is [Integer(id), at] {
      cleared.push({ id, base_updated_at: at.text(), })
    }
  }
  let now = self.judge_settings(
    "judges",
    "WHERE person_id = \{judge} ORDER BY id LIMIT 1",
  )
  let was = self.judge_settings("offline_base_judge", "")
  { scores, cleared, settings: if now != was { now } else { None }, }
}

///|
/// How many things a judge has changed, as they'd count them: a score cleared and given again is one.
pub fn Store::unsent(self : Store, judge : Int64) -> Int32 raise @db.SqlError {
  let c = self.offline_changes(judge)
  let mut count = c.scores.length()
  for gone in c.cleared {
    let key = self
      .query(
        "SELECT heat_id, slot, person_id FROM offline_base_scores WHERE id = ?",
        [@db.int(gone.id)],
      )
      .get(0)
    let again = c.scores
      .iter()
      .any(s => {
        key is Some([heat, slot, person]) &&
        (s.heat_id, s.slot, s.person_id) ==
        (heat.int(), slot.int(), person.int())
      })
    if !again {
      count += 1
    }
  }
  if c.settings is Some(_) {
    count += 1
  }
  count
}

///|
pub fn Store::apply_cleared(
  self : Store,
  judge : Int64,
  cleared : Array[ClearedScore],
  conflicts : Array[Conflict],
  told : Ref[Bool],
) -> Int32 raise @db.SqlError {
  let mut count = 0
  for c in cleared {
    guard self.held("WHERE id = ? AND judge_id = ?", [
        @db.int(c.id),
        @db.int(judge),
      ])
      is Some(h) else {
      continue
    }
    if c.base_updated_at is Some(base) && base != h.updated_at {
      conflicts.push({ id: c.id, reason: Changed, })
    }
    self.destroy_score(c.id)
    told.val = told.val || h.values.said()
    count += 1
  }
  count
}

///|
pub fn Store::apply_scores(
  self : Store,
  judge : Int64,
  scores : Array[ScoreChange],
  conflicts : Array[Conflict],
  told : Ref[Bool],
) -> Int32 raise @db.SqlError {
  let mut count = 0
  for c in scores {
    let key : ScoreKey = {
      heat_id: c.heat_id,
      slot: c.slot,
      person_id: c.person_id,
    }
    let values : ScoreValues = {
      value: c.value,
      good: c.good,
      bad: c.bad,
      comments: c.comments,
    }
    let mut stale = false
    let mut target : Held? = None
    if c.id is Some(id) {
      target = self.held("WHERE id = ? AND judge_id = ?", [
        @db.int(id),
        @db.int(judge),
      ])
      match target {
        Some(h) =>
          stale = c.base_updated_at is Some(base) && base != h.updated_at
        None => conflicts.push({ id, reason: Deleted, })
      }
    }
    if target is None {
      target = self.held_by_key(judge, key)
    }
    match target {
      Some(h) =>
        if h.key != key || h.values != values {
          if stale {
            conflicts.push({ id: h.id, reason: Changed, })
          }
          self.save_score(h.id, key, values)
          told.val = told.val || values.said()
          count += 1
        } else {
          self.give(h, values)
        }
      None => {
        // Keep the id the score has in the judge's copy if nothing here has had it yet.
        let seq = match
          self.query("SELECT seq FROM sqlite_sequence WHERE name = 'scores'", []) {
          [[Integer(n)], ..] => n
          _ => 0
        }
        let keep = if c.local_id is Some(n) && n > seq { Some(n) } else { None }
        self.create_score(keep, judge, key, values)
        told.val = told.val || values.said()
        count += 1
      }
    }
  }
  count
}

///|
/// Applies what `offline_changes` wrote, in one transaction. `clears_first=false` is the order
/// showcase and Red Ballroom had, which loses a score cleared and then given again.
pub fn Store::apply_offline_changes(
  self : Store,
  judge : Int64,
  changes : OfflineChanges,
  clears_first~ : Bool = true,
) -> Applied raise @db.SqlError {
  self.exec("BEGIN IMMEDIATE", [])
  errdefer (self.exec("ROLLBACK", []) catch { _ => () })
  let conflicts = []
  let told = Ref(false)
  let mut count = 0
  if clears_first {
    count += self.apply_cleared(judge, changes.cleared, conflicts, told)
  }
  count += self.apply_scores(judge, changes.scores, conflicts, told)
  if !clears_first {
    count += self.apply_cleared(judge, changes.cleared, conflicts, told)
  }
  if changes.settings is Some(st) {
    self.set_judge(judge, st)
  }
  self.exec("COMMIT", [])
  { count, conflicts, told: told.val, }
}

///|
/// Whether there's anything in a score, or it only says whose the couple is.
pub fn ScoreValues::said(self : ScoreValues) -> Bool {
  [self.value, self.good, self.bad, self.comments].any(v => v is Some(_))
}

///|
/// Gives a judge's settings, making them if there are none, and leaves them alone if they're the same.
fn Store::set_judge(
  self : Store,
  judge : Int64,
  s : JudgeSettings,
) -> Unit raise @db.SqlError {
  let show = s.show_assignments.unwrap_or("first")
  let now = @db.Text((self.db.now)())
  match
    self.query(
      "SELECT id, sort, show_assignments FROM judges WHERE person_id = ? ORDER BY id LIMIT 1",
      [@db.int(judge)],
    ) {
    [[id, sort, shown], ..] =>
      if sort.text() != s.sort || shown.text() != Some(show) {
        self.exec(
          "UPDATE judges SET sort = ?, show_assignments = ?, updated_at = ? WHERE id = ?",
          [@db.opt_text(s.sort), Text(show), now, id],
        )
      }
    _ =>
      self.exec(
        "INSERT INTO judges (person_id, sort, show_assignments, created_at, updated_at) VALUES (?, ?, ?, ?, ?)",
        [@db.int(judge), @db.opt_text(s.sort), Text(show), now, now],
      )
  }
}
