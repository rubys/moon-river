///|
/// Makes the heats of the whole event again (`schedule_heats`). A locked category stays as it is, and
/// what was added to it since has no number.
///
/// Returns whether scores were removed, with the scratched heats they were for.
fn Site::schedule(self : Site) -> Bool raise {
  let event = self.event()
  let scored = self.tidy()
  let agenda = agenda(self.db)
  let all = self.bookings(agenda)
  let size = (id : Int64?) => {
    let own = id
      .bind(id => agenda.categories.get(id))
      .bind(c => c.max_heat_size)
    match own {
      Some(most) => most.to_int()
      None => event.max_heat_size.map(n => n.to_int()).unwrap_or(ANY)
    }
  }
  let limits : Limits = {
    level: event.heat_range_level.unwrap_or(0),
    age: event.heat_range_age.unwrap_or(0),
    size,
  }
  let pieces = self.pieces(event, agenda, all)
  let groups = rounds(pieces, event.heat_order, limits, self.deal)
  let groups = self.in_agenda_order(event, agenda, groups)
  if event.heat_range_level == Some(0) {
    let level = (g : Group) => g.pieces[0].first().entry.level_id
    groups.stable_sort_by((a, b) => level(a).compare(level(b)))
  }
  let groups = self.pack_multis(agenda, groups, size)
  self.number(groups)
  if event.heat_order is ("R" | "A" | "D") {
    self.make_available(size)
  }
  // Ballrooms go by the agenda, unless someone chose one for the heat it was.
  self.db.exec(
    "UPDATE heats SET ballroom = NULL WHERE ballroom IS NOT NULL AND ballroom <> ''",
    [],
  )
  scored
}

///|
/// What's gone before heats are made: scratched ones, entries without any, and scores that say
/// nothing, which only assigned judges. Heats of a hidden copy of a dance that isn't needed go to the
/// dance itself, and those of a competition to the part they belong to.
fn Site::tidy(self : Site) -> Bool raise {
  let ids = sql => self.db.query(sql, []).filter_map(r => r[0].int())
  self.db.exec(
    "DELETE FROM scores WHERE value IS NULL AND comments IS NULL AND good IS NULL AND bad IS NULL",
    [],
  )
  let scored = destroy(
    self.db,
    "heats",
    ids("SELECT id FROM heats WHERE number < 0"),
  )
  ignore(
    destroy(
      self.db,
      "entries",
      ids(
        "SELECT id FROM entries WHERE id NOT IN (SELECT entry_id FROM heats WHERE entry_id IS NOT NULL)",
      ),
    ),
  )
  for kind in ["open", "closed"] {
    let copies : Array[@rows.Dance] = @rows.select(
      self.db,
      "WHERE \"order\" < 0 AND \{kind}_category_id IN (SELECT id FROM categories WHERE routines = 0) ORDER BY id",
      [],
    )
    for copy in copies {
      match self.whole_dance(copy) {
        Some(whole) =>
          self.db.exec("UPDATE heats SET dance_id = ? WHERE dance_id = ?", [
            Integer(whole),
            Integer(copy.id),
          ])
        None => {
          let last = self.db.count("SELECT max(\"order\") FROM dances", [])
          ignore(
            @rows.update(self.db, copy, { ..copy, order: Some(last + 1), }),
          )
        }
      }
    }
  }
  for
    r in self.db.query(
      "SELECT DISTINCT name FROM dances WHERE id IN (SELECT dance_id FROM multi_levels)",
      [],
    ) {
    if r[0].text() is Some(name) {
      self.sort_out(name)
    }
  }
  scored
}

///|
/// Every dance's place by its order, which for the copies of a dance is that of the last. The parts of
/// a competition follow one another there.
fn Site::places(self : Site, agenda : Agenda) -> Map[Int64, Double] raise {
  let ids = sql => {
    Map::from_iter(
      self.db
      .query(sql, [])
      .iter()
      .filter_map(r => r[0].int().map(id => (id, ()))),
    )
  }
  let whole = ids("SELECT DISTINCT parent_id FROM multis")
  let split = ids("SELECT DISTINCT dance_id FROM multi_levels")
  let named : Map[String, Array[@rows.Dance]] = Map([])
  for _, dance in agenda.dances {
    named.get_or_init(dance.name, () => []).push(dance)
  }
  let places = Map([])
  for _, dances in named {
    let orders = dances.map(d => d.order.unwrap_or(0))
    orders.sort_by((a, b) => b.compare(a))
    let last = orders[0].to_double()
    let parted = dances.any(d => whole.contains(d.id)) &&
      dances.any(d => split.contains(d.id))
    for i, order in orders {
      places[order] = if parted { last + i.to_double() * 0.001 } else { last }
    }
  }
  places
}

///|
fn Site::bookings(self : Site, agenda : Agenda) -> Array[Booking] raise {
  let heats : Array[@rows.Heat] = @rows.select(self.db, "ORDER BY id", [])
  let entries : Array[@rows.Entry] = @rows.select(self.db, "", [])
  let entries = by(entries, e => e.id)
  let people : Array[@rows.Person] = @rows.select(self.db, "", [])
  let people = by(people, p => p.id)
  let solos : Array[@rows.Solo] = @rows.select(self.db, "ORDER BY id DESC", [])
  let solos = by(solos, s => s.heat_id)
  let pro = self.professional()
  let places = self.places(agenda)
  heats.filter_map(heat => {
    guard entries.get(heat.entry_id) is Some(entry) &&
      people.get(entry.lead_id) is Some(lead) &&
      people.get(entry.follow_id) is Some(follow) &&
      agenda.dances.get(heat.dance_id) is Some(dance) else {
      return None
    }
    let solo = solos.get(heat.id)
    let pro = pro.contains(entry.id)
    let category = agenda.category({
      number: heat.number.unwrap_or(0),
      category: heat.category.unwrap_or(""),
      dance: dance.id,
      pro,
      own: solo.bind(s => s.category_override_id),
    })
    Some({
      heat,
      entry,
      lead,
      follow,
      dance,
      solo,
      pro,
      category: category.map(c => c.id),
      order: places.get(dance.order.unwrap_or(0)).unwrap_or(0),
    })
  })
}

///|
/// The entries that have no student.
fn Site::professional(self : Site) -> Map[Int64, Unit] raise {
  Map::from_iter(
    self.db
    .query(
      "SELECT e.id FROM entries e JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE \{PRO}",
      [],
    )
    .iter()
    .filter_map(r => r[0].int().map(id => (id, ()))),
  )
}

///|
/// The heats, or blocks of them, in the order to take them.
fn Site::pieces(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  all : Array[Booking],
) -> Array[Piece] raise {
  // Open and closed heats are the same kind when they can be danced together.
  let together = event.heat_range_cat == Some(1)
  let routines = agenda.categories
    .values()
    .filter(c => c.routines == Some(true))
    .map(c => c.id)
    .to_array()
  let kind = (b : Booking) => {
    let kind = match b.kind() {
      "Open" => 1
      "Solo" => 2
      "Multi" => 3
      _ => 0
    }
    if b.pro {
      kind + 4
    } else if together && kind == 0 {
      1
    } else {
      kind
    }
  }
  let early = if event.heat_order == "A" { self.earliness() } else { _ => 0 }
  let single = (b : Booking) => {
    let own = b.solo
      .bind(s => s.category_override_id)
      .bind(id => routines.search(id))
    let (order, kind) = match own {
      Some(i) =>
        (1000.0 + b.solo.bind(s => s.order).unwrap_or(0).to_double(), 4 + i)
      None => (b.order, kind(b))
    }
    { heats: [b], block: false, order, kind, rank: early(b), }
  }
  let pieces : Array[Piece] = all.map(single)
  sort_members(pieces, !together)
  if event.heat_order != "B" {
    return pieces
  }
  // Blocks: a couple's open or closed heats of a category. One that dances something twice has a
  // second block for that.
  let loose : Array[Piece] = []
  let couples : Map[(Int64, String, Int64), Array[Booking]] = Map([])
  for piece in pieces {
    let b = piece.first()
    match b.category {
      Some(category) if !b.pro && b.kind() is ("Open" | "Closed") =>
        couples.get_or_init((b.entry.id, b.kind(), category), () => []).push(b)
      _ => loose.push(piece)
    }
  }
  let blocks : Array[Array[Booking]] = []
  for _, heats in couples {
    let layers : Array[Array[Booking]] = []
    let times : Map[Double, Int32] = Map([])
    for b in heats {
      let n = times.get(b.order).unwrap_or(0)
      times[b.order] = n + 1
      if n == layers.length() {
        layers.push([])
      }
      layers[n].push(b)
    }
    blocks.append(layers)
  }
  // All of a category's blocks have the place of its first dance, so that any can be danced together.
  let places : Map[Int64?, Double] = Map([])
  for block in blocks {
    block.stable_sort_by((a, b) => a.dance.order.compare(b.dance.order))
    let first = block[0]
    let known = places.get(first.category).unwrap_or(first.order)
    places[first.category] = @cmp.minimum(known, first.order)
  }
  let pieces = [
    ..blocks.map(heats => {
      heats,
      block: true,
      order: places.get(heats[0].category).unwrap_or(0),
      kind: kind(heats[0]),
      // The longest go first, so that shorter ones fit in with them.
      rank: -heats.length(),
    }),
    ..loose,
  ]
  sort_members(pieces, !together)
  pieces
}

///|
/// Puts the heats in the order of the agenda, and starts its categories' later parts where they
/// belong (`reorder`).
fn Site::in_agenda_order(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  groups : Array[Group],
) -> Array[Group] raise {
  let singles : Map[Int64?, Array[Group]] = Map([])
  let solos : Map[Int64?, Array[Group]] = Map([])
  let multis : Map[Int64?, Array[Group]] = Map([])
  for group in groups {
    let list = match group.pieces[0].first().kind() {
      "Solo" => solos
      "Multi" => multis
      _ => singles
    }
    list.get_or_init(group.category(), () => []).push(group)
  }
  let categories = agenda.categories.values().to_array()
  categories.stable_sort_by((a, b) => {
    a.order.unwrap_or(0).compare(b.order.unwrap_or(0))
  })
  let sections : Array[(Int64, @rows.CatExtension?, Array[Group])] = []
  for category in [..categories.map(c => Some(c)), None] {
    let id = category.map(c => c.id)
    let of = (list : Map[Int64?, Array[Group]]) => list.get(id).unwrap_or([])
    let mixed = if event.intermix {
      intermixed(of(singles))
    } else {
      of(singles)
    }
    let alone = of(solos)
    alone.stable_sort_by((a, b) => {
      let key = (g : Group) => {
        let b = g.pieces[0].first()
        (b.solo.bind(s => s.order).unwrap_or(0), b.heat.id)
      }
      key(a).compare(key(b))
    })
    let mut heats = [..mixed, ..alone, ..of(multis)]
    guard category is Some(category) else {
      sections.push((999, None, heats))
      continue
    }
    if category.locked == Some(true) {
      heats = as_they_were(heats)
      if heats.is_empty() {
        ignore(
          @rows.update(self.db, category, { ..category, locked: Some(false), }),
        )
      }
    }
    let split = category.split.unwrap_or("")
    let parts = self.fit_parts(
      category.id,
      @rows.select(self.db, "WHERE category_id = ? ORDER BY part", [
        Integer(category.id),
      ]),
      split,
      heats.length().to_int64(),
    )
    if !parts.is_empty() {
      let sizes = split_sizes(split)
      let next = () => {
        let size = sizes.remove(0)
        if sizes.is_empty() {
          sizes.push(size)
        }
        size.to_int()
      }
      let mut rest = heats[next():]
      heats = heats[:heats.length() - rest.length()].to_owned()
      for part in parts {
        let size = @cmp.minimum(next(), rest.length())
        if size <= 0 {
          break
        }
        sections.push(
          (part.order.unwrap_or(999), Some(part), rest[:size].to_owned()),
        )
        rest = rest[size:]
      }
    }
    sections.push((category.order.unwrap_or(999), None, heats))
  }
  sections.stable_sort_by((a, b) => a.0.compare(b.0))
  let all : Array[Group] = []
  for section in sections {
    if section.1 is Some(part) {
      let start = Some(all.length().to_int64() + 1)
      ignore(@rows.update(self.db, part, { ..part, start_heat: start, }))
    }
    all.append(section.2)
  }
  all
}

///|
/// The heats of a locked category, by the numbers they have. Those without one stay out.
fn as_they_were(groups : Array[Group]) -> Array[Group] {
  let heats : Map[Double, Array[Piece]] = Map([])
  for group in groups {
    for piece in group.pieces {
      for b in piece.heats {
        let number = b.heat.number.unwrap_or(0)
        if number > 0 {
          heats
          .get_or_init(number, () => [])
          .push({ ..piece, heats: [b], block: false, })
        }
      }
    }
  }
  let list = heats.iter().to_array()
  list.sort_by((a, b) => a.0.compare(b.0))
  list.map(x => { pieces: x.1, })
}

///|
/// Dances competitions at once where they can be: the parts of one, or those with the same dances and
/// length that follow one another in a category.
fn Site::pack_multis(
  self : Site,
  agenda : Agenda,
  groups : Array[Group],
  size : (Int64?) -> Int32,
) -> Array[Group] raise {
  let parts : Array[@rows.MultiLevel] = @rows.select(self.db, "ORDER BY id", [])
  let couples = Map::from_iter(
    parts.iter().map(p => (p.dance_id, p.couple_type)),
  )
  let split : Map[String, Unit] = Map([])
  for _, dance in agenda.dances {
    if couples.contains(dance.id) && dance.order.unwrap_or(0) >= 1 {
      split[dance.name] = ()
    }
  }
  let dances : Map[Int64, Array[String]] = Map([])
  for
    r in self.db.query(
      "SELECT DISTINCT m.parent_id, d.id, d.name FROM multis m JOIN dances d ON d.id = m.dance_id ORDER BY d.name",
      [],
    ) {
    if (r[0].int(), r[2].text()) is (Some(id), Some(name)) {
      dances.get_or_init(id, () => []).push(name)
    }
  }
  let locked = (id : Int64?) => {
    id.bind(id => agenda.categories.get(id)).bind(c => c.locked) == Some(true)
  }
  let first = (g : Group) => g.pieces[0].first()
  // Whether this one can be danced along with the next.
  let goes_with = (a : Group, b : Group) => {
    let (x, y) = (first(a), first(b))
    if x.kind() != "Multi" ||
      y.kind() != "Multi" ||
      a.category() != b.category() ||
      locked(a.category()) {
      return false
    }
    if split.contains(x.dance.name) {
      return y.dance.name == x.dance.name
    }
    x.dance.multi_category_id is Some(_) &&
    y.dance.multi_category_id == x.dance.multi_category_id &&
    y.dance.heat_length == x.dance.heat_length &&
    dances.get(y.dance.id).unwrap_or([]) == dances.get(x.dance.id).unwrap_or([]) &&
    !split.contains(y.dance.name)
  }
  let all : Array[Group] = []
  let mut at = 0
  while at < groups.length() {
    let start = at
    at += 1
    while at < groups.length() && goes_with(groups[start], groups[at]) {
      at += 1
    }
    let run = groups[start:at].to_owned()
    if run.length() > 1 {
      all.append(pack(run, size(run[0].category()), couples))
    } else {
      all.append(run)
    }
  }
  all
}

///|
/// Gives the heats their numbers. A run of blocks has one for each dance.
fn Site::number(self : Site, groups : Array[Group]) -> Unit raise {
  let mut number = 0
  let give = (b : Booking) => {
    self.set_number(b.heat.id, b.heat.number.unwrap_or(0), number.to_double())
  }
  for group in groups {
    if !group.pieces.any(m => m.block) {
      number += 1
      for piece in group.pieces {
        give(piece.first())
      }
      continue
    }
    let dances : Map[Double, Array[Booking]] = Map([])
    for piece in group.pieces {
      for b in piece.heats {
        dances.get_or_init(b.order, () => []).push(b)
      }
    }
    let list = dances.iter().to_array()
    list.sort_by((a, b) => a.0.compare(b.0))
    for x in list {
      number += 1
      for b in x.1 {
        give(b)
      }
    }
  }
}

///|
fn Site::set_number(
  self : Site,
  heat : Int64,
  was : Double,
  number : Double,
) -> Unit raise {
  if was != number {
    self.db.exec("UPDATE heats SET number = ?, updated_at = ? WHERE id = ?", [
      Real(number),
      Text((self.db.now)()),
      Integer(heat),
    ])
  }
}

///|
/// Does what a button does that's there only while the agenda isn't locked. A page from before it was
/// still has the button.
fn Site::unless_locked(
  self : Site,
  path : String,
  act : () -> Answer raise,
) -> Answer raise {
  if self.event().locked {
    self.redirect(path, notice="The agenda is locked; unlock it to do that.")
  } else {
    act()
  }
}

///|
/// The Redo button of the agenda's page.
fn Site::redo_agenda(self : Site) -> Answer raise {
  let scored = self.db.transaction(() => self.schedule())
  {
    ..self.redirect(
      self.categories_path(),
      notice="\{self.last_heat()} heats generated.",
    ),
    broadcasts: if scored {
      [self.score_update()]
    } else {
      []
    },
  }
}

///|
/// The Redo button of the page with the heats.
fn Site::redo(self : Site) -> Answer raise {
  let scored = self.db.transaction(() => self.schedule())
  let mut notice = "\{self.last_heat()} heats generated."
  let locked = self.db.count("SELECT count(*) FROM categories WHERE locked", [])
  if locked > 0 &&
    self.db.count("SELECT count(*) FROM heats WHERE number = 0", []) > 0 {
    notice = "\{notice} \{locked} categories locked."
  }
  let broadcasts = if scored { [self.score_update()] } else { [] }
  { ..self.redirect(self.heats_path(), notice~), broadcasts, }
}

///|
fn Site::last_heat(self : Site) -> Int64 raise {
  self.db.count("SELECT CAST(max(number) AS INTEGER) FROM heats", [])
}
