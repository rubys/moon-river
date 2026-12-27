///|
/// A category's solos, in the order they'll be danced.
priv struct SoloGroup {
  /// 0: they aren't in the agenda.
  category : Int64
  name : String
  /// How many come before the category's break, if it's split.
  break_after : Int64?
  solos : Array[Couple]
}

///|
fn order_of(c : Couple) -> Int64 {
  c.solo.bind(s => s.order).unwrap_or(-1)
}

///|
/// Every solo, by category in the agenda's order.
fn Site::solo_groups(self : Site) -> Array[SoloGroup] raise {
  let agenda = agenda(self.db)
  let (all, _) = couples(self.db, "category = 'Solo'", [])
  let all = all.filter(c => c.solo is Some(_))
  let id = (c : Couple) => c.solo.map(s => s.id).unwrap_or(0)
  all.sort_by((a, b) => {
    match order_of(a).compare(order_of(b)) {
      0 => id(a).compare(id(b))
      n => n
    }
  })
  let groups : Map[Int64, SoloGroup] = Map([])
  for c in all {
    let place = agenda.place(c.placed())
    let category = place.bind(p => agenda.categories.get(p.category))
    let group = groups.get_or_init(category.map(c => c.id).unwrap_or(0), () => {
      category: category.map(c => c.id).unwrap_or(0),
      name: category.map(c => c.name).unwrap_or("Unscheduled"),
      break_after: category
      .bind(c => c.split)
      .bind(split => {
        if @web.is_blank(split) {
          None
        } else {
          @web.cast_int(split)
        }
      }),
      solos: [],
    })
    group.solos.push(c)
  }
  let place = (g : SoloGroup) => {
    agenda.categories.get(g.category).bind(c => c.order).unwrap_or(0)
  }
  let groups = groups.values().to_array()
  groups.stable_sort_by((a, b) => place(a).compare(place(b)))
  groups
}

///|
/// Those before and after a category's break, which stay on their side of it.
fn SoloGroup::halves(self : SoloGroup) -> Array[Array[Couple]] {
  match self.break_after {
    Some(n) if n > 0 && self.solos.length().to_int64() > n =>
      [self.solos[:n.to_int()].to_owned(), self.solos[n.to_int():].to_owned()]
    _ => [self.solos]
  }
}

///|
/// Puts solos in this order: `places` are the places they have between them. Those with heat numbers
/// share those out again, in order. One without a number isn't given one, and one that's scratched
/// stays so. Returns whether any has a number.
fn Site::reorder(
  self : Site,
  solos : Array[Couple],
  places : Array[Int64],
) -> Bool raise {
  let numbers = solos.map(c => c.number()).filter(n => n > 0)
  numbers.sort()
  let mut next = 0
  for i, c in solos {
    if c.number() > 0 {
      ignore(
        @rows.update(self.db, c.heat, { ..c.heat, number: Some(numbers[next]), }),
      )
      next += 1
    }
    if c.solo is Some(solo) {
      ignore(@rows.update(self.db, solo, { ..solo, order: Some(places[i]), }))
    }
  }
  next > 0
}

///|
/// What open pages are told once solos have been reordered.
fn Site::reordered(self : Site, numbered : Bool) -> Array[Broadcast] raise {
  self.heats_changed(
    self.event(),
    { total: None, numbered, scored: false, },
    self.any_scores(),
  )
}

///|
/// Puts every solo in a new order within its category.
fn Site::sort_solos(
  self : Site,
  sorted : (Array[Couple]) -> Array[Couple],
  notice : String,
) -> Answer raise {
  let order = []
  for group in self.solo_groups() {
    for half in group.halves() {
      order.append(sorted(half))
    }
  }
  let numbered = self.db.transaction(() => {
    self.reorder(order, Array::makei(order.length(), i => i.to_int64() + 1))
  })
  {
    ..self.redirect(self.solos_path(), notice~),
    broadcasts: self.reordered(numbered),
  }
}

///|
fn Site::solos_by_level(self : Site) -> Answer raise {
  self.sort_solos(
    solos => {
      solos.stable_sort_by((a, b) => a.entry.level_id.compare(b.entry.level_id))
      solos
    },
    "solos sorted by level",
  )
}

///|
/// How close together anyone's solos are: the fewest from one to their next, and a sum that's more
/// the closer they are.
fn closeness(order : Array[Array[Int64]]) -> (Int32, Double) {
  let last : Map[Int64, Int32] = Map([])
  let mut least = order.length()
  let mut sum = 0.0
  for at, people in order {
    for person in people {
      if last.get(person) is Some(before) {
        let gap = at - before
        if gap == 0 {
          continue
        }
        if gap < least {
          least = gap
        }
        sum += 1.0 / gap.to_double()
      }
      last[person] = at
    }
  }
  (least, sum)
}

///|
/// Solos in an order that gives everyone time between theirs, to change: a random one, and then
/// pairs change places for as long as that helps.
fn Site::spread(self : Site, solos : Array[Couple]) -> Array[Couple] {
  let n = solos.length()
  if n < 2 {
    return solos
  }
  let order = (self.deal)(n).map(i => solos[i])
  let people = order.map(c => {
    [c.lead, c.follow, ..c.formation.map(m => m.1)]
    .map(p => p.id)
    .filter(id => id != 0)
  })
  let mut best = closeness(people)
  // As many as showcase tries, but for a very long list, which would hold up everyone else.
  let most = 40_000_000 / n
  let mut tries = if n * n * 3 < most { n * n * 3 } else { most }
  while tries > 0 {
    let picks = (self.deal)(n)
    for k = 0; k + 1 < n && tries > 0; k = k + 2 {
      tries -= 1
      let (i, j) = (picks[k], picks[k + 1])
      people.swap(i, j)
      let now = closeness(people)
      if now.0 > best.0 || (now.0 == best.0 && now.1 < best.1) {
        best = now
        order.swap(i, j)
      } else {
        people.swap(i, j)
      }
    }
  }
  order
}

///|
fn Site::solos_by_gap(self : Site) -> Answer raise {
  self.sort_solos(
    solos => self.spread(solos),
    "solos optimized for maximum gaps",
  )
}

///|
/// Moves a solo to another's place, as when it's dragged there.
fn Site::solo_drop(self : Site, request : @web.Request) -> Answer raise {
  let id = name => request.params.get(name).bind(@web.cast_int).unwrap_or(-1)
  let source : @rows.Solo = find(self.db, id("source"))
  let target : @rows.Solo = find(self.db, id("target"))
  let (group, numbered) = self.db.transaction(() => {
    let twice = self.db.count(
        "SELECT count(*) - count(DISTINCT ifnull(\"order\", 0)) FROM solos",
        [],
      ) >
      0
    if twice {
      // Everyone needs a place of their own to be moved to.
      self.db.exec(
        "UPDATE solos SET \"order\" = (SELECT n FROM (SELECT id AS i, row_number() OVER (ORDER BY \"order\", id) AS n FROM solos) WHERE i = solos.id)",
        [],
      )
    }
    let has = (g : SoloGroup) => {
      g.solos.iter().any(c => c.solo is Some(s) && s.id == source.id)
    }
    guard self.solo_groups().iter().find_first(has) is Some(group) else {
      raise NotFound
    }
    let order = (id : Int64) => {
      self.db
      .value("SELECT \"order\" FROM solos WHERE id = ?", [Integer(id)])
      .int()
      .unwrap_or(0)
    }
    let (from, to) = (order(source.id), order(target.id))
    let between = group.solos.filter(c => {
      let at = order_of(c)
      if from > to {
        at >= to && at <= from
      } else {
        at >= from && at <= to
      }
    })
    let places = between.map(order_of)
    let moved = if between.is_empty() {
      []
    } else if from > to {
      [
        between[between.length() - 1],
        ..between[:between.length() - 1].to_owned(),
      ]
    } else {
      [..between[1:].to_owned(), between[0]]
    }
    (group, self.reorder(moved, places))
  })
  let broadcasts = self.reordered(numbered)
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return { ..self.redirect(self.categories_path()), broadcasts, }
  }
  let now = self
    .solo_groups()
    .iter()
    .find_first(g => g.category == group.category)
    .unwrap_or(group)
  let update = {
    stream: "",
    action: "replace",
    target: now.dom_id(),
    content: solos_group(self, self.solos_list([now]), now),
  }
  { response: update.response(), broadcasts, }
}

///|
/// The id of its part of the page.
fn SoloGroup::dom_id(self : SoloGroup) -> String {
  "category_\{self.category}"
}

///|
/// The page of every solo.
priv struct SolosList {
  event : @rows.Event
  groups : Array[SoloGroup]
  dances : Map[Int64, @rows.Dance]
  studios : Map[Int64, String]
}

///|
fn Site::solos_list(self : Site, groups : Array[SoloGroup]) -> SolosList raise {
  let dances : Array[@rows.Dance] = @rows.select(self.db, "", [])
  {
    event: self.event(),
    groups,
    dances: by(dances, d => d.id),
    studios: names_by_id(self.db, "SELECT id, name FROM studios", []),
  }
}

///|
fn Site::solos_page(self : Site, page : Page) -> Page raise {
  page.showing(solos_page(self, page, self.solos_list(self.solo_groups())))
}

///|
/// Everyone on a solo's side of the floor: 0 for leads, and 1 for follows. The others in a formation
/// take turns.
fn Couple::side(self : Couple, side : Int32) -> Array[@rows.Person] {
  let seen : Map[Int64, @rows.Person] = Map([])
  let first = if side == 0 { self.lead } else { self.follow }
  if first.id != 0 {
    seen[first.id] = first
  }
  for i, dancer in self.formation {
    if i % 2 == side {
      seen[dancer.1.id] = dancer.1
    }
  }
  seen.values().to_array()
}

///|
/// What a solo is, or its level.
fn Couple::solo_level(self : Couple) -> String {
  let nobody = self.entry.lead_id == 0 && self.entry.follow_id == 0
  if !self.formation.is_empty() && nobody && self.entry.instructor_id is Some(_) {
    "Studio Formation"
  } else if self.entry.lead_id > 0 &&
    is_professional(self.lead) &&
    is_professional(self.follow) {
    if self.pro_formation() {
      "Pro Formation"
    } else {
      "Pro Solo"
    }
  } else {
    self.level.map(l => l.name).unwrap_or("")
  }
}

///|
fn Couple::pro_formation(self : Couple) -> Bool {
  self.entry.lead_id > 0 &&
  is_professional(self.lead) &&
  is_professional(self.follow) &&
  !self.formation.is_empty() &&
  self.formation.iter().all(m => is_professional(m.1))
}

///|
/// The studio a solo is for, and what to call it. If its professionals are from several, those too.
fn SolosList::studio(self : SolosList, c : Couple) -> (Int64, String, String?) {
  let id = match c.entry.studio_id {
    Some(id) => id
    None => c.studio.map(s => s.id).unwrap_or(0)
  }
  let name = self.studios.get(id).unwrap_or("")
  if !c.pro_formation() {
    return (id, name, None)
  }
  let names : Map[String, Unit] = Map([])
  for p in [c.lead, c.follow, ..c.formation.map(m => m.1)] {
    if p.studio_id.bind(id => self.studios.get(id)) is Some(name) {
      names[name] = ()
    }
  }
  let names = names.keys().to_array()
  names.sort_by((a, b) => a.lexical_compare(b))
  if names.length() > 1 {
    (id, "Multiple", Some(names.join(", ")))
  } else {
    (id, name, None)
  }
}

///|
/// A studio's solos, and those of the studios it's paired with.
fn Site::studio_solos(self : Site, page : Page, id : Int64) -> Page raise {
  let _ : @rows.Studio = find(self.db, id)
  let studios = self.with_pairs(Some(id))
  let list = studios.map(i => i.to_string()).join(", ")
  let (all, _) = couples(
    self.db,
    "id IN (SELECT heat_id FROM solos) AND number >= 0 AND entry_id IN (SELECT e.id FROM entries e JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE l.studio_id IN (\{list}) OR f.studio_id IN (\{list}))",
    [],
  )
  all.stable_sort_by((a, b) => a.number().compare(b.number()))
  let named = names_by_id(self.db, "SELECT id, name FROM studios", [])
  let songs = names_by_id(
    self.db,
    "SELECT a.record_id, b.content_type FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = a.blob_id WHERE a.record_type = 'Solo' AND a.name = 'song_file' ORDER BY a.id DESC",
    [],
  )
  page.showing(
    studio_solos(
      self,
      page,
      id,
      studios.map(i => named.get(i).unwrap_or("")).join(" and "),
      agenda(self.db),
      all,
      songs,
    ),
  )
}
