///|
/// The most couples a final has.
const FINALISTS = 8

///|
/// A final: who was called back, in the order this judge ranks them.
priv struct Final {
  couples : Array[Couple]
  /// When several competitions share the heat, each with its name.
  splits : Array[(Int64, String, Array[Couple])]
  /// Whether opening it changed any scores.
  scored : Bool
}

///|
/// Those who go on to the final (`determine_callbacks`): everyone if they all fit, or else those with
/// the most callbacks. Couples with as many as each other go on together or not at all.
fn called_back(
  db : @db.Db,
  number : Double,
  couples : Array[Couple],
  length : Int64?,
) -> Array[Couple] raise {
  if couples.length() <= FINALISTS {
    return couples
  }
  let rows = db.query(
    "SELECT h.entry_id, count(*) FROM scores s JOIN heats h ON h.id = s.heat_id WHERE h.number = ? AND (?2 IS NULL OR s.slot <= ?2) AND s.value >= '1' GROUP BY 1 ORDER BY 2 DESC",
    [Real(number), @db.opt_int(length)],
  )
  let on : Array[Int64] = []
  for i = 0; i < rows.length(); {
    let same = rows.filter(r => r[1] == rows[i][1])
    if on.length() + same.length() > FINALISTS {
      break
    }
    on.append(same.map(r => r[0].int().unwrap_or(0)))
    continue i + same.length()
  }
  couples.filter(c => on.contains(c.entry.id))
}

///|
/// A score's rank. One without a value is 0, before any.
fn rank_of(h : @scoring.Held) -> Int64 {
  h.values.value.bind(@web.cast_int).unwrap_or(0)
}

///|
/// Opens a final (`final_scores`). Couples this judge hasn't ranked are dealt the ranks left over, in
/// a random order, and keep them.
fn Site::final_of(
  self : Site,
  judge : Int64,
  number : Double,
  couples : Array[Couple],
  slot : Int64?,
  length : Int64?,
  agenda : Agenda,
) -> Final raise {
  let dances = couples.map(c => c.heat.dance_id)
  let dances = dances
    .iter()
    .mapi((i, d) => (i, d))
    .filter(x => dances.search(x.1) == Some(x.0))
    .map(x => x.1)
    .to_array()
  if dances.length() < 2 {
    let on = called_back(self.db, number, couples, length)
    let (ranked, scored) = self.rank(judge, couples, on, slot)
    return { couples: ranked, splits: [], scored, }
  }
  // Several competitions at once.
  dances.stable_sort_by((a, b) => {
    let order = d => agenda.dances.get(d).bind(d => d.order).unwrap_or(0)
    order(a).compare(order(b))
  })
  let splits = []
  let mut any = false
  for dance in dances {
    let split = couples.filter(c => c.heat.dance_id == dance)
    let on = called_back(self.db, number, split, length)
    if on.is_empty() {
      continue
    }
    let (ranked, scored) = self.rank(judge, on, on, slot, as_entered=true)
    any = any || scored
    let level : @rows.MultiLevel? = @rows.first(
      self.db,
      "WHERE dance_id = ? ORDER BY id",
      [Integer(dance)],
    )
    let name = match level {
      Some(level) => level.name
      None => agenda.dances.get(dance).map(d => d.name).unwrap_or("")
    }
    splits.push((dance, name, ranked))
  }
  {
    couples: splits.iter().flat_map(s => s.2.iter()).to_array(),
    splits,
    scored: any,
  }
}

///|
/// The finalists in the order the judge ranks them, and whether any scores changed for it. Scores of
/// those in the heat who aren't in the final go. Couples ranked the same are in the order they were
/// scored, or with `as_entered`, entered.
fn Site::rank(
  self : Site,
  judge : Int64,
  heat : Array[Couple],
  finalists : Array[Couple],
  slot : Int64?,
  as_entered~ : Bool = false,
) -> (Array[Couple], Bool) raise {
  let store : @scoring.Store = { db: self.db, }
  let last = finalists.length().to_int64()
  let kept : Array[(Int64, Couple)] = []
  let mut scored = false
  let there = []
  for c in heat {
    let key : @scoring.ScoreKey = {
      heat_id: Some(c.heat.id),
      slot,
      person_id: None,
    }
    if store.held_by_key(judge, key) is Some(h) {
      there.push((h, c))
    }
  }
  there.sort_by((a, b) => a.0.id.compare(b.0.id))
  for x in there {
    let (h, c) = x
    if !finalists.any(f => f.entry.id == c.entry.id) {
      if !self.read_only {
        store.destroy_score(h.id)
        scored = scored || h.values.said()
      }
    } else if rank_of(h) <= last {
      kept.push((rank_of(h), c))
    }
  }
  let left = Array::makei(finalists.length(), i => i.to_int64() + 1).filter(n => {
    !kept.any(k => k.0 == n)
  })
  let waiting = finalists.filter(f => !kept.any(k => k.1.entry.id == f.entry.id))
  let order = (self.deal)(waiting.length())
  for i, which in order {
    let c = waiting[which]
    let rank = left.get(i)
    kept.push((rank.unwrap_or(0), c))
    if self.read_only {
      continue
    }
    let value = Some(rank.map(n => n.to_string()).unwrap_or(""))
    let key : @scoring.ScoreKey = {
      heat_id: Some(c.heat.id),
      slot,
      person_id: None,
    }
    match store.held_by_key(judge, key) {
      Some(h) => store.give(h, { ..h.values, value, })
      None =>
        store.create_score(None, judge, key, {
          value,
          good: None,
          bad: None,
          comments: None,
        })
    }
    scored = true
  }
  if as_entered {
    let place = (c : Couple) => {
      heat.search_by(o => o.heat.id == c.heat.id).unwrap_or(0)
    }
    kept.stable_sort_by((a, b) => place(a.1).compare(place(b.1)))
  }
  kept.stable_sort_by((a, b) => a.0.compare(b.0))
  (kept.map(k => k.1), scored)
}
