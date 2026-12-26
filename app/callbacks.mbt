///|
/// How a competition's callbacks came out.
priv struct Callbacks {
  name : String
  /// Most callbacks first.
  couples : Array[Called]
}

///|
priv struct Called {
  couple : Couple
  votes : Int32
  /// Whether they went on to the final.
  on : Bool
  /// Who called them back.
  judges : Array[String]
}

///|
/// Who was called back in each competition with a semi-final, once a final has been scored too, in
/// the order they were danced (`process_dance_for_callbacks`).
fn Site::all_callbacks(self : Site) -> Array[Callbacks] raise {
  let judges : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE id IN (SELECT judge_id FROM scores WHERE slot IS NOT NULL)",
    [],
  )
  let judges = by(judges, j => j.id)
  let levels : Array[@rows.MultiLevel] = @rows.select(
    self.db,
    "ORDER BY id DESC",
    [],
  )
  let levels = by(levels, l => l.dance_id)
  // Each dance's heats that have been scored. Those made by a split have the name of the original.
  let danced = self.db.query(
    (
      #|SELECT d.id, d.name, h.number, (SELECT count(DISTINCT number) FROM heats WHERE dance_id = d.id AND number >= 1)
      #|FROM dances d JOIN heats h ON h.dance_id = d.id
      #|WHERE d.semi_finals AND h.number >= 1 AND h.id IN (SELECT heat_id FROM scores)
      #|GROUP BY d.id, h.number ORDER BY h.number, d."order", d.id
    ),
    [],
  )
  let same = (a : Array[@db.Value], b : Array[@db.Value]) => {
    a[1] == b[1] && a[0] != b[0]
  }
  let list = []
  for r in danced {
    guard r is [Integer(dance), Text(name), number, Integer(heats), ..] else {
      continue
    }
    let number = number.real().unwrap_or(0)
    let couples = self.callbacks(dance, number, judges)
    if couples.is_empty() {
      continue
    }
    let others = danced.filter(o => same(r, o))
    let heat = if heats > 1 || !others.is_empty() {
      " - Heat \{number_text(number)}"
    } else {
      ""
    }
    let part = match levels.get(dance) {
      Some(level) if others.any(o => o[2] == r[2]) => " (\{level.name})"
      _ => ""
    }
    list.push({ name: "\{name}\{heat}\{part}", couples, })
  }
  list
}

///|
fn Site::callbacks(
  self : Site,
  dance : Int64,
  number : Double,
  judges : Map[Int64, @rows.Person],
) -> Array[Called] raise {
  let which = "dance_id = ? AND number = ?"
  let args : Array[@db.Value] = [Integer(dance), Real(number)]
  let scores : Array[@rows.Score] = @rows.select(
    self.db,
    "WHERE heat_id IN (SELECT id FROM heats WHERE \{which}) AND slot IS NOT NULL AND value <> '' ORDER BY slot, id",
    args,
  )
  // The last that's been scored is the final.
  let last = scores
    .iter()
    .fold(init=0L, (most, s) => most.max(s.slot.unwrap_or(0)))
  let votes = scores.filter(s => s.slot.unwrap_or(0) < last)
  if votes.is_empty() {
    return []
  }
  let (couples, _) = couples(self.db, which, args)
  let on = called_back(self.db, number, couples, Some(last - 1))
  let list = []
  for c in couples {
    let given = votes.filter(s => s.heat_id == Some(c.heat.id))
    if given.is_empty() {
      continue
    }
    let given = given.filter(s => s.value.bind(@web.cast_int).unwrap_or(0) >= 1)
    let by : Array[Int64] = []
    for s in given {
      if !by.contains(s.judge_id) {
        by.push(s.judge_id)
      }
    }
    // The same order for every couple.
    by.sort()
    list.push({
      couple: c,
      votes: given.length(),
      on: on.any(o => o.entry.id == c.entry.id),
      judges: by.filter_map(id => judges.get(id)).map(j => display_name(j.name)),
    })
  }
  list.stable_sort_by((a, b) => {
    let key = (c : Called) => (-c.votes, c.couple.lead.back.unwrap_or(0))
    key(a).compare(key(b))
  })
  list
}

///|
/// The callbacks page (`scores#callbacks`). It asks again, by POST, when a score is saved.
fn Site::callbacks_page(self : Site, page : Page, details : Bool) -> Page raise {
  let updated = self.db.value("SELECT max(updated_at) FROM scores", [])
  page.showing(
    callbacks_page(
      self,
      page,
      self.event(),
      self.callbacks_path(details),
      updated.text().map(t => "\{t[:19]} UTC"),
      self.all_callbacks(),
    ),
  )
}

///|
fn Site::callbacks_again(self : Site) -> Answer raise {
  let update : Broadcast = {
    stream: "",
    action: "replace",
    target: "callbacks-scores",
    content: callbacks_list(self, self.event(), self.all_callbacks()),
  }
  { response: update.response(), broadcasts: [], }
}
