///|
/// A competition that's split: each part is a dance of its own with the same name, and a row that says
/// which couples are in it. The multi-dance is one of them, and the others are hidden: their order is
/// negative.

///|
/// A couple's heat of a competition.
priv struct Contestant {
  heat : @rows.Heat
  entry : @rows.Entry
  lead : @rows.Person
  follow : @rows.Person
}

///|
/// What to do to a competition's parts.
priv enum Resplit {
  /// Have a part end at this level, or split it there.
  Levels(Int64)
  Ages(Int64)
  /// `pro_am_vs_amateur` or `amateur_lead_follow`.
  Couples(String)
  /// Put a couple type together with the others.
  Together
  Rename(String)
}

///|
/// The change would leave couples in no part, or in more than one.
priv suberror Misplaced {
  Misplaced(Int32)
}

///|
/// `determine_couple_type`.
fn couple_type(lead : @rows.Person, follow : @rows.Person) -> String {
  match (is_professional(lead), is_professional(follow)) {
    (true, true) => "Professional"
    (false, true) if is_student(lead) => "Amateur Lead"
    (true, false) if is_student(follow) => "Amateur Follow"
    _ => "Amateur Couple"
  }
}

///|
/// Whether two ranges have a number in common, where one without an end is all of them. One that ends
/// before it starts has none: showcase made those for nobody.
fn in_common(a : (Int64?, Int64?), b : (Int64?, Int64?)) -> Bool {
  match (a, b) {
    ((Some(a0), Some(a1)), (Some(b0), Some(b1))) =>
      a0 <= a1 && b0 <= b1 && a0 <= b1 && b0 <= a1
    _ => true
  }
}

///|
fn levels_of(part : @rows.MultiLevel) -> (Int64?, Int64?) {
  (part.start_level, part.stop_level)
}

///|
fn ages_of(part : @rows.MultiLevel) -> (Int64?, Int64?) {
  (part.start_age, part.stop_age)
}

///|
fn least(ids : Array[Int64]) -> Int64? {
  ids.iter().minimum()
}

///|
fn most(ids : Array[Int64]) -> Int64? {
  ids.iter().maximum()
}

///|
/// The parts of a competition, in the order they were made.
fn Site::parts_of(self : Site, name : String) -> Array[@rows.MultiLevel] raise {
  @rows.select(
    self.db,
    "WHERE dance_id IN (SELECT id FROM dances WHERE name = ?) ORDER BY id",
    [Text(name)],
  )
}

///|
/// Everyone in a competition, or in one dance of it.
fn Site::contestants(
  self : Site,
  name : String,
  dance? : Int64,
) -> Array[Contestant] raise {
  let which = "dance_id IN (SELECT id FROM dances WHERE name = ?1) AND (?2 IS NULL OR dance_id = ?2)"
  let args = [@db.Text(name), @db.opt_int(dance)]
  let heats : Array[@rows.Heat] = @rows.select(
    self.db,
    "WHERE \{which} ORDER BY id",
    args,
  )
  let entries : Array[@rows.Entry] = @rows.select(
    self.db,
    "WHERE id IN (SELECT entry_id FROM heats WHERE \{which})",
    args,
  )
  let entries = by(entries, e => e.id)
  let people : Array[@rows.Person] = @rows.select(self.db, "", [])
  let people = by(people, p => p.id)
  heats.filter_map(heat => {
    guard entries.get(heat.entry_id) is Some(entry) &&
      people.get(entry.lead_id) is Some(lead) &&
      people.get(entry.follow_id) is Some(follow) else {
      return None
    }
    Some({ heat, entry, lead, follow, })
  })
}

///|
fn Contestant::belongs(self : Contestant, part : @rows.MultiLevel) -> Bool {
  divided_for(part, self.entry, self.lead, self.follow)
}

///|
/// What a part is called: everything that it's split by. A level or age may have been removed since.
fn Site::part_name(self : Site, part : @rows.MultiLevel) -> String raise {
  let range = (column, table, from : Int64?, to : Int64?) => {
    let names = self.db
      .query(
        "SELECT \{column} FROM \{table} WHERE id BETWEEN ? AND ? ORDER BY id",
        [@db.opt_int(from), @db.opt_int(to)],
      )
      .map(r => r[0].text().unwrap_or(""))
    match names {
      [] => None
      [one] => Some(one)
      [first, .., last] => Some("\{first} - \{last}")
    }
  }
  let levels = match
    range("name", "levels", part.start_level, part.stop_level) {
    Some(names) => names
    None => "Level \{part.start_level.unwrap_or(0)}"
  }
  let name = match range("description", "ages", part.start_age, part.stop_age) {
    Some(ages) => "\{levels} \{ages}"
    None => levels
  }
  match part.couple_type {
    None | Some("" | "Pro-Am") => name
    Some(kind) => "\{kind} - \{name}"
  }
}

///|
/// Saves a part as changed, named for what it's split by now.
fn Site::change_part(
  self : Site,
  was : @rows.MultiLevel,
  now : @rows.MultiLevel,
) -> Unit raise {
  ignore(@rows.update(self.db, was, { ..now, name: self.part_name(now), }))
}

///|
/// The multi-dance itself, of those with its name.
fn Site::multi_dance(self : Site, name : String) -> @rows.Dance? raise {
  @rows.first(self.db, "WHERE name = ? AND \"order\" >= 0 ORDER BY id", [
    Text(name),
  ])
}

///|
/// Adds a part, with a hidden dance like the multi-dance unless it's given one.
fn Site::add_part(
  self : Site,
  main : @rows.Dance,
  part : @rows.MultiLevel,
  dance? : Int64,
) -> Unit raise {
  let dance_id = match dance {
    Some(id) => id
    None => {
      let lowest = self.db
        .value("SELECT min(\"order\") FROM dances", [])
        .int()
        .unwrap_or(0)
      let blank : @rows.Dance = @rows.Row::blank()
      let id = @rows.insert(self.db, {
        ..main,
        id: 0,
        order: Some((if lowest < 0 { lowest } else { 0 }) - 1),
        limit: blank.limit,
        row: None,
        col: None,
      })
      let children : Array[@rows.Multi] = @rows.select(
        self.db,
        "WHERE parent_id = ? ORDER BY id",
        [Integer(main.id)],
      )
      for child in children {
        ignore(@rows.insert(self.db, { ..child, id: 0, parent_id: id, }))
      }
      id
    }
  }
  let part = { ..part, dance_id, }
  ignore(@rows.insert(self.db, { ..part, id: 0, name: self.part_name(part), }))
}

///|
/// Removes a hidden dance of a competition. Its heats go back to the multi-dance: they'd be destroyed
/// with it.
fn Site::remove_hidden(self : Site, id : Int64) -> Unit raise {
  let dance : @rows.Dance = find(self.db, id)
  guard dance.order.unwrap_or(0) < 0 &&
    self.multi_dance(dance.name) is Some(main) else {
    return
  }
  self.db.exec("UPDATE heats SET dance_id = ? WHERE dance_id = ?", [
    Integer(main.id),
    Integer(id),
  ])
  ignore(destroy(self.db, "dances", [id]))
}

///|
fn Site::remove_part(self : Site, part : @rows.MultiLevel) -> Unit raise {
  ignore(destroy(self.db, "multi_levels", [part.id]))
  self.remove_hidden(part.dance_id)
}

///|
/// One part is no split at all.
fn Site::unsplit_if_whole(self : Site, name : String) -> Unit raise {
  guard self.parts_of(name) is [part] else { return }
  ignore(destroy(self.db, "multi_levels", [part.id]))
  for
    r in self.db.query(
      "SELECT id FROM dances WHERE name = ? AND \"order\" < 0",
      [Text(name)],
    ) {
    if r[0].int() is Some(id) {
      self.remove_hidden(id)
    }
  }
}

///|
/// The parts that start in what another has taken start after it.
fn Site::start_after(
  self : Site,
  parts : Array[@rows.MultiLevel],
  level : Int64,
) -> Unit raise {
  for part in parts {
    self.change_part(part, { ..part, start_level: Some(level + 1), })
  }
}

///|
/// Has a part end at a level. Levels are split before ages, so parts for the same levels that are
/// split by age change together.
fn Site::split_levels(
  self : Site,
  main : @rows.Dance,
  part : @rows.MultiLevel,
  stop : Int64,
) -> Unit raise {
  let old = part.stop_level.unwrap_or(0)
  if stop == old || stop < part.start_level.unwrap_or(0) {
    return
  }
  let siblings = self
    .parts_of(main.name)
    .filter(p => p.couple_type == part.couple_type)
  let same = siblings.filter(p => levels_of(p) == levels_of(part))
  let later = siblings.filter(p => p.start_level.unwrap_or(0) > old)
  for p in same {
    self.change_part(p, { ..p, stop_level: Some(stop), })
  }
  if stop < old {
    let next = least(later.filter_map(p => p.start_level))
    self.start_after(later.filter(p => p.start_level == next), stop)
    if later.is_empty() {
      let (start_age, stop_age) = if same.length() > 1 {
        (None, None)
      } else {
        ages_of(part)
      }
      self.add_part(main, {
        ..part,
        start_level: Some(stop + 1),
        stop_level: Some(old),
        start_age,
        stop_age,
      })
    }
  } else {
    let (taken, rest) = (
      later.filter(p => p.stop_level.unwrap_or(0) <= stop),
      later.filter(p => p.stop_level.unwrap_or(0) > stop),
    )
    for p in taken {
      self.remove_part(p)
    }
    self.start_after(rest.filter(p => p.start_level.unwrap_or(0) <= stop), stop)
    self.unsplit_if_whole(main.name)
  }
}

///|
/// Has a part end at an age, or splits it there.
fn Site::split_ages(
  self : Site,
  main : @rows.Dance,
  part : @rows.MultiLevel,
  stop : Int64,
) -> Unit raise {
  let same = (p : @rows.MultiLevel) => {
    p.couple_type == part.couple_type && levels_of(p) == levels_of(part)
  }
  let siblings = self.parts_of(main.name).filter(same)
  siblings.stable_sort_by((a, b) => a.start_age.compare(b.start_age))
  let there = self
    .contestants(main.name)
    .filter(c => c.belongs({ ..part, start_age: None, stop_age: None, }))
    .map(c => c.entry.age_id)
  guard least(there) is Some(youngest) && most(there) is Some(oldest) else {
    return
  }
  let start = part.start_age.unwrap_or(youngest)
  let old = part.stop_age.unwrap_or(oldest)
  if stop == old || stop < start {
    return
  }
  let at = siblings.search_by(p => p.id == part.id).unwrap_or(0)
  let later = siblings[at + 1:].to_owned()
  self.change_part(part, {
    ..part,
    start_age: Some(start),
    stop_age: Some(stop),
  })
  let begin = (p : @rows.MultiLevel) => {
    self.change_part(p, { ..p, start_age: Some(stop + 1), })
  }
  if stop < old {
    match later {
      [next, ..] => begin(next)
      [] =>
        self.add_part(main, {
          ..part,
          start_age: Some(stop + 1),
          stop_age: Some(old),
        })
    }
    return
  }
  for p in later {
    if p.stop_age.unwrap_or(0) <= stop {
      // (Someone there may be in no part, and isn't placed by what's done afterwards.)
      self.db.exec(
        "UPDATE heats SET dance_id = ? WHERE dance_id = ? AND entry_id IN (SELECT id FROM entries WHERE level_id BETWEEN ? AND ? AND age_id <= ?)",
        [
          Integer(part.dance_id),
          Integer(p.dance_id),
          @db.opt_int(part.start_level),
          @db.opt_int(part.stop_level),
          Integer(stop),
        ],
      )
      self.remove_part(p)
    } else {
      if p.start_age.unwrap_or(0) <= stop {
        begin(p)
      }
      break
    }
  }
  // All of the ages again, unless another part has some of the same levels, and the other ages.
  let parts = self.parts_of(main.name)
  guard parts.filter(same) is [left] else { return }
  let apart = (p : @rows.MultiLevel) => {
    p.id == left.id ||
    !in_common(levels_of(p), levels_of(left)) ||
    (
      !blank(p.couple_type) &&
      !blank(left.couple_type) &&
      p.couple_type != left.couple_type
    )
  }
  if parts.iter().all(apart) {
    self.change_part(left, { ..left, start_age: None, stop_age: None, })
    self.unsplit_if_whole(main.name)
  }
}

///|
/// Splits a part, or all of it, by who's a professional. Each kind has the levels that it has couples
/// in.
fn Site::split_couples(
  self : Site,
  main : @rows.Dance,
  part : @rows.MultiLevel?,
  how : String,
) -> Unit raise {
  let kinds = match how {
    "pro_am_vs_amateur" => ["Pro-Am", "Amateur Couple"]
    "amateur_lead_follow" =>
      ["Amateur Lead", "Amateur Follow", "Amateur Couple"]
    _ => return
  }
  let kind_of = (c : Contestant) => {
    let kind = couple_type(c.lead, c.follow)
    if kinds.contains(kind) {
      kind
    } else {
      "Pro-Am"
    }
  }
  let all = match part {
    Some(part) =>
      self
      .contestants(main.name, dance=part.dance_id)
      .filter(c => c.belongs(part))
    None => self.contestants(main.name, dance=main.id)
  }
  let levels : Map[String, Array[Int64]] = Map([])
  for c in all {
    levels.get_or_init(kind_of(c), () => []).push(c.entry.level_id)
  }
  if levels.length() < 2 {
    return
  }
  let blank : @rows.MultiLevel = @rows.Row::blank()
  let of = kind => {
    levels
    .get(kind)
    .map(ids => {
      ..part.unwrap_or(blank),
      couple_type: Some(kind),
      start_level: least(ids),
      stop_level: most(ids),
    })
  }
  for i, now in kinds.filter_map(of) {
    match part {
      Some(part) if i == 0 => self.change_part(part, now)
      None if i == 0 => self.add_part(main, now, dance=main.id)
      _ => self.add_part(main, now)
    }
  }
}

///|
/// Puts a couple type's part together with all that have a level and an age in common with it, and
/// with those.
fn Site::together_again(
  self : Site,
  main : @rows.Dance,
  part : @rows.MultiLevel,
) -> Unit raise {
  if blank(part.couple_type) {
    return
  }
  let others = self.parts_of(main.name).filter(p => p.id != part.id)
  let mut now = { ..part, couple_type: None, }
  while others.search_by(p => {
          in_common(levels_of(p), levels_of(now)) &&
          in_common(ages_of(p), ages_of(now))
        })
        is Some(at) {
    let other = others.remove(at)
    // None, for all of them, unless both say.
    let both = (a : Int64?, b : Int64?, pick : (Array[Int64]) -> Int64?) => {
      match (a, b) {
        (Some(a), Some(b)) => pick([a, b])
        _ => None
      }
    }
    now = {
      ..now,
      start_level: both(now.start_level, other.start_level, least),
      stop_level: both(now.stop_level, other.stop_level, most),
      start_age: both(now.start_age, other.start_age, least),
      stop_age: both(now.stop_age, other.stop_age, most),
    }
    self.remove_part(other)
  }
  if levels_of(now) == levels_of(part) && ages_of(now) == ages_of(part) {
    // It may have been given a name.
    let kinds = ["Pro-Am", "Amateur Couple", "Amateur Lead", "Amateur Follow"]
    let name = kinds
      .iter()
      .find_first(k => part.name.has_prefix("\{k} - "))
      .map(k => part.name[k.length() + 3:].to_owned())
      .unwrap_or(part.name)
    ignore(@rows.update(self.db, part, { ..now, name, }))
  } else {
    self.change_part(part, now)
  }
  if now.start_age is None {
    self.unsplit_if_whole(main.name)
  }
}

///|
/// The first split of a competition: up to a level or an age, and the rest.
fn Site::first_split(
  self : Site,
  main : @rows.Dance,
  how : Resplit,
) -> Unit raise {
  let all = self.contestants(main.name, dance=main.id)
  let levels = all.map(c => c.entry.level_id)
  let ages = all.map(c => c.entry.age_id)
  guard least(levels) is Some(low) &&
    most(levels) is Some(high) &&
    least(ages) is Some(young) &&
    most(ages) is Some(old) else {
    return
  }
  let blank : @rows.MultiLevel = @rows.Row::blank()
  let part = { ..blank, start_level: Some(low), stop_level: Some(high), }
  match how {
    Levels(at) if at < high => {
      self.add_part(main, { ..part, stop_level: Some(at), }, dance=main.id)
      self.add_part(main, { ..part, start_level: Some(at + 1), })
    }
    Ages(at) if at < old => {
      self.add_part(
        main,
        { ..part, start_age: Some(young), stop_age: Some(at), },
        dance=main.id,
      )
      self.add_part(main, {
        ..part,
        start_age: Some(at + 1),
        stop_age: Some(old),
      })
    }
    Couples(how) => self.split_couples(main, None, how)
    _ => ()
  }
}

///|
/// The heats that aren't in exactly one part.
fn misplaced(
  all : Array[Contestant],
  parts : Array[@rows.MultiLevel],
) -> Array[Contestant] {
  if parts.is_empty() {
    return []
  }
  all.filter(c => parts.filter(p => c.belongs(p)).length() != 1)
}

///|
/// What the form asks for, if it's anything.
fn resplit_of(params : @web.Params) -> Resplit? {
  let id = name => {
    params.get(name).map(v => @web.cast_int(v).unwrap_or(0)).filter(n => n > 0)
  }
  if id("stop_level") is Some(level) {
    return Some(Levels(level))
  }
  if id("stop_age") is Some(age) {
    return Some(Ages(age))
  }
  match params.get("couple_split") {
    Some(how) if !@web.is_blank(how) => return Some(Couples(how))
    Some(_) if !blank(params.get("multi_level_id")) => return Some(Together)
    _ => ()
  }
  params.get("name").filter(n => !@web.is_blank(n)).map(n => Rename(n))
}

///|
/// Puts every couple of a competition in the part they belong to.
fn Site::sort_out(self : Site, name : String) -> Unit raise {
  let parts = self.parts_of(name)
  if parts.is_empty() {
    return
  }
  for c in self.contestants(name) {
    if parts.iter().find_first(p => c.belongs(p)) is Some(part) &&
      part.dance_id != c.heat.dance_id {
      self.db.exec("UPDATE heats SET dance_id = ? WHERE id = ?", [
        Integer(part.dance_id),
        Integer(c.heat.id),
      ])
    }
  }
}

///|
/// Splits a competition, or changes how it's split. Every couple is in one part afterwards, or nothing
/// is changed.
fn Site::split_multi(self : Site, params : @web.Params) -> Answer raise {
  let id = @web.cast_int(params.get("dance").unwrap_or("")).unwrap_or(0)
  let dance : @rows.Dance = find(self.db, id)
  let main = self.multi_dance(dance.name).unwrap_or(dance)
  let mut notice = None
  self.db.transaction(() => {
    let before = misplaced(
      self.contestants(dance.name),
      self.parts_of(dance.name),
    ).map(c => c.heat.id)
    let part = match params.get("multi_level_id") {
      Some(id) if !@web.is_blank(id) =>
        match
          self
          .parts_of(dance.name)
          .iter()
          .find_first(p => @web.cast_int(id) == Some(p.id)) {
          Some(part) => Some(part)
          None => raise NotFound
        }
      _ => None
    }
    match (resplit_of(params), part) {
      (Some(how), None) => self.first_split(main, how)
      (Some(Levels(level)), Some(part)) => self.split_levels(main, part, level)
      (Some(Ages(age)), Some(part)) => self.split_ages(main, part, age)
      (Some(Couples(how)), Some(part)) =>
        self.split_couples(main, Some(part), how)
      (Some(Together), Some(part)) => self.together_again(main, part)
      (Some(Rename(name)), Some(part)) =>
        ignore(@rows.update(self.db, part, { ..part, name, }))
      (None, _) => ()
    }
    self.sort_out(dance.name)
    let parts = self.parts_of(dance.name)
    let all = self.contestants(dance.name)
    let after = misplaced(all, parts).filter(c => !before.contains(c.heat.id))
    if !after.is_empty() {
      let couples = Map::from_iter(after.iter().map(c => (c.entry.id, ())))
      raise Misplaced(couples.length())
    }
  }) catch {
    Misplaced(n) =>
      notice = Some(
        "Nothing was changed: that would leave \{n} \{if n == 1 { "couple" } else { "couples" }} in no split, or in more than one.",
      )
    e => raise e
  }
  self.redirect(self.dance_entries_path(id), notice?)
}

///|
/// Makes one competition of a multi-dance again.
fn Site::reset_splits(self : Site, dance : String?) -> Answer raise {
  let dance : @rows.Dance = find(
    self.db,
    @web.cast_int(dance.unwrap_or("")).unwrap_or(0),
  )
  let main = self.multi_dance(dance.name).unwrap_or(dance)
  self.db.transaction(() => {
    let parts = self.parts_of(dance.name)
    ignore(destroy(self.db, "multi_levels", parts.map(p => p.id)))
    for
      r in self.db.query(
        "SELECT id FROM dances WHERE name = ? AND \"order\" < 0",
        [Text(dance.name)],
      ) {
      if r[0].int() is Some(id) {
        self.remove_hidden(id)
      }
    }
  })
  self.redirect(self.dance_entries_path(main.id))
}
