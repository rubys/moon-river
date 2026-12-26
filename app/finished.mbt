///|
/// A heat's row: a couple dancing in it.
priv struct Dancing {
  id : Int64
  category : String
  dance : Int64
}

///|
/// A judge's score, as far as knowing whether they've finished goes.
priv struct Given {
  heat : Int64
  slot : Int64?
  /// It holds something: a mark, or what was good or bad.
  marked : Bool
  /// It holds that or a comment.
  said : Bool
}

///|
/// Which heats a judge has finished.
priv struct Progress {
  /// Everyone in each heat, by its number.
  heats : Map[Double, Array[Dancing]]
  given : Map[Double, Array[Given]]
  dances : Map[Int64, @rows.Dance]
  /// The dance that each is a part of, for those that are.
  whole : Map[Int64, Int64]
  /// Judges are assigned couples, so only their own count.
  assigned : Bool
}

///|
fn progress(
  db : @db.Db,
  dances : Map[Int64, @rows.Dance],
  judge : Int64,
  assigned~ : Bool,
) -> Progress raise {
  let heats : Map[Double, Array[Dancing]] = Map([])
  for
    r in db.query(
      "SELECT number, id, category, dance_id FROM heats ORDER BY id",
      [],
    ) {
    heats
    .get_or_init(r[0].real().unwrap_or(0), () => [])
    .push({
      id: r[1].int().unwrap_or(0),
      category: r[2].text().unwrap_or(""),
      dance: r[3].int().unwrap_or(0),
    })
  }
  let given : Map[Double, Array[Given]] = Map([])
  for
    r in db.query(
      "SELECT h.number, s.heat_id, s.slot, coalesce(s.value, s.good, s.bad) IS NOT NULL, coalesce(s.value, s.good, s.bad, s.comments) IS NOT NULL FROM scores s JOIN heats h ON h.id = s.heat_id WHERE s.judge_id = ?",
      [Integer(judge)],
    ) {
    given
    .get_or_init(r[0].real().unwrap_or(0), () => [])
    .push({
      heat: r[1].int().unwrap_or(0),
      slot: r[2].int(),
      marked: r[3].bool(),
      said: r[4].bool(),
    })
  }
  let whole : Map[Int64, Int64] = Map([])
  let multis : Array[@rows.Multi] = @rows.select(db, "ORDER BY id DESC", [])
  for m in multis {
    whole[m.dance_id] = m.parent_id
  }
  // Without scores of any kind, a judge hasn't been assigned any.
  let assigned = assigned &&
    db.count("SELECT count(*) FROM scores WHERE judge_id = ?", [Integer(judge)]) >
    0
  { heats, given, dances, whole, assigned, }
}

///|
/// Whether the judge has said something in this heat.
fn Progress::started(self : Progress, number : Double) -> Bool {
  self.given.get(number).unwrap_or([]).any(g => g.said)
}

///|
/// Whether nothing is left for the judge to do in this heat.
fn Progress::finished(self : Progress, number : Double) -> Bool {
  let everyone = self.heats.get(number).unwrap_or([])
  let given = self.given.get(number).unwrap_or([])
  let several = everyone.any(h => h.category == "Multi")
  if !self.assigned {
    let said = given.filter(g => g.said)
    return if several {
      self.all_danced(everyone, everyone, said)
    } else {
      everyone.all(h => said.any(g => g.heat == h.id))
    }
  }
  if everyone.any(h => h.category == "Solo") && !self.started(number) {
    return false
  }
  if given.is_empty() {
    return true
  }
  let marked = given.filter(g => g.marked)
  if several {
    let mine = everyone.filter(h => given.any(g => g.heat == h.id))
    self.all_danced(everyone, mine, marked)
  } else {
    marked.length() == given.length()
  }
}

///|
/// Whether these couples are scored in every dance of a heat that may have several.
fn Progress::all_danced(
  self : Progress,
  everyone : Array[Dancing],
  couples : Array[Dancing],
  scores : Array[Given],
) -> Bool {
  guard everyone is [first, ..] else { return true }
  let part = self.dances.get(first.dance)
  let whole = match self.whole.get(first.dance) {
    Some(id) => self.dances.get(id)
    None => None
  }
  let length = match (if whole is None { part } else { whole }) {
    Some({ heat_length: Some(n), .. }) if first.category == "Multi" => n
    _ => 0
  }
  let slots = 1L.until(length + 1).to_array()
  if length <= 0 {
    return couples.all(h => scores.any(s => s.heat == h.id))
  }
  let semi_finals = [part, whole]
    .iter()
    .any(d => d is Some({ semi_finals: true, .. }))
  if semi_finals && self.holds_whole_dances(everyone) && largest(everyone) > 8 {
    // Couples without a score weren't called back, and opening a final ranks everyone in it. So it's
    // enough that each dance of both has scores.
    return 1L.until(length * 2 + 1).all(n => scores.any(s => s.slot == Some(n)))
  }
  // A score that names no dance is for them all.
  couples.all(h => {
    let own = scores.filter(s => s.heat == h.id)
    own.any(s => s.slot is None) ||
    slots.all(n => own.any(s => s.slot == Some(n)))
  })
}

///|
/// How many couples are in the largest of the dances sharing a heat.
fn largest(everyone : Array[Dancing]) -> Int32 {
  let mut most = 0
  for h in everyone {
    let n = everyone.filter(o => o.dance == h.dance).length()
    if n > most {
      most = n
    }
  }
  most
}

///|
/// Whether everyone who dances these dances does it in this heat.
fn Progress::holds_whole_dances(
  self : Progress,
  everyone : Array[Dancing],
) -> Bool {
  self.heats
  .iter()
  .all(entry => {
    let (number, others) = entry
    number <= 0 ||
    others.any(o => o.id == everyone[0].id) ||
    !others.any(o => everyone.any(h => h.dance == o.dance))
  })
}
