///|
/// A dance in the list, with what's danced of it, its hidden copies included.
priv struct ListedDance {
  dance : @rows.Dance
  /// Their ids and names, for the dance and then its copies.
  categories : Array[(Int64, String)]
  entries : Int64
  heats : Int64
  songs : Int64
}

///|
priv struct DanceList {
  single : Array[ListedDance]
  multi : Array[ListedDance]
  /// Whether any dance has songs.
  songs : Bool
}

///|
fn total(rows : Array[ListedDance], of : (ListedDance) -> Int64) -> Int64 {
  rows.fold(init=0L, (sum, row) => sum + of(row))
}

///|
/// A dance has hidden copies, by the same name, when it's also in a category of routines or one for
/// professionals. A multi-dance's are its parts.
fn hidden(dance : @rows.Dance) -> Bool {
  dance.order.unwrap_or(0) < 0
}

///|
fn Site::dance_list(self : Site) -> DanceList raise {
  let all : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY \"order\"", [])
  let counts = (sql : String) => {
    Map::from_iter(
      self.db
      .query(sql, [])
      .iter()
      .map(r => (r[0].int().unwrap_or(0), r[1].int().unwrap_or(0))),
    )
  }
  let entries = counts(
    "SELECT dance_id, count(*) FROM heats WHERE number >= 1 GROUP BY dance_id",
  )
  let heats = counts(
    "SELECT dance_id, count(DISTINCT number) FROM heats WHERE number >= 1 GROUP BY dance_id",
  )
  let songs = counts("SELECT dance_id, count(*) FROM songs GROUP BY dance_id")
  let names = names_by_id(self.db, "SELECT id, name FROM categories", [])
  let copies : Map[String, Array[@rows.Dance]] = Map([])
  for dance in all {
    if hidden(dance) {
      copies.get_or_init(dance.name, () => []).push(dance)
    }
  }
  let row = (dance : @rows.Dance) => {
    let same = [dance, ..copies.get(dance.name).unwrap_or([])]
    let count = (of : Map[Int64, Int64]) => {
      same.fold(init=0L, (n, d) => n + of.get(d.id).unwrap_or(0))
    }
    let of = (d : @rows.Dance) => {
      if dance.heat_length is Some(_) {
        [d.multi_category_id, d.pro_multi_category_id]
      } else {
        [
          d.closed_category_id,
          d.open_category_id,
          d.solo_category_id,
          d.pro_closed_category_id,
          d.pro_open_category_id,
          d.pro_solo_category_id,
        ]
      }
    }
    let ids = if dance.heat_length is Some(_) {
      of(dance)
    } else {
      same.map(of).flatten()
    }
    {
      dance,
      categories: ids.filter_map(id => {
        id.map(id => (id, names.get(id).unwrap_or("")))
      }),
      entries: count(entries),
      heats: count(heats),
      songs: count(songs),
    }
  }
  let shown = all.filter(d => !hidden(d))
  {
    single: shown.filter(d => d.heat_length is None).map(row),
    multi: shown.filter(d => d.heat_length is Some(_)).map(row),
    songs: !songs.is_empty(),
  }
}

///|
fn Site::dances_index(self : Site, page : Page) -> Page raise {
  page.showing(dances_index(self, page, self.dance_list()))
}

///|
/// Moves a dance to another's place, as when it's dragged there.
fn Site::dance_drop(
  self : Site,
  page : Page,
  request : @web.Request,
) -> Answer raise {
  let id = name => request.params.get(name).bind(@web.cast_int).unwrap_or(-1)
  let source : @rows.Dance = find(self.db, id("source"))
  let target : @rows.Dance = find(self.db, id("target"))
  let (from, to) = (source.order.unwrap_or(0), target.order.unwrap_or(0))
  let (low, high) = if from > to { (to, from) } else { (from, to) }
  self.db.transaction(() => {
    let between : Array[@rows.Dance] = @rows.select(
      self.db,
      "WHERE \"order\" BETWEEN ? AND ? ORDER BY \"order\"",
      [Integer(low), Integer(high)],
    )
    let n = between.length()
    let places = between.map(d => d.order)
    for i, dance in between {
      let place = if from > to { (i + 1) % n } else { (i + n - 1) % n }
      ignore(@rows.update(self.db, dance, { ..dance, order: places[place], }))
    }
  })
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return self.redirect(self.dances_path())
  }
  let page = { ..page, notice: Some("\{source.name} was successfully moved."), }
  let update = {
    stream: "",
    action: "replace",
    target: "dances",
    content: dances_index(self, page, self.dance_list()),
  }
  { response: update.response(), broadcasts: [], }
}

///|
/// A dance's form.
priv struct DanceForm {
  id : Int64?
  form : @web.Form
  dance : @rows.Dance
  event : @rows.Event
  categories : Array[(String, String)]
  /// For each category, those that all of its dances have: the form's script fills them in.
  alike : String
}

///|
fn Site::categories_alike(self : Site) -> String raise {
  let dances : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY id", [])
  let each = self.db
    .query("SELECT id FROM categories ORDER BY id", [])
    .filter_map(r => r[0].int())
    .map(category => {
      let within = dances.filter(d => {
        [d.open_category_id, d.closed_category_id, d.solo_category_id].contains(
          Some(category),
        )
      })
      let same = (field : String, of : (@rows.Dance) -> Int64?) => {
        let ids = Map::from_iter(within.iter().map(d => (of(d), ())))
          .keys()
          .to_array()
        match ids {
          [Some(id)] => Some("\"\{field}\":\{id}")
          [None] => Some("\"\{field}\":null")
          _ => None
        }
      }
      let same = [
        same("dance_open_category_id", d => d.open_category_id),
        same("dance_closed_category_id", d => d.closed_category_id),
        same("dance_solo_category_id", d => d.solo_category_id),
      ].filter_map(s => s)
      "\"\{category}\":{\{same.join(",")}}"
    })
  "{\{each.join(",")}}"
}

///|
fn Site::dance_form(
  self : Site,
  id : Int64?,
  dance : @rows.Dance,
  errors~ : Array[@web.FieldError] = [],
) -> DanceForm raise {
  {
    id,
    form: { model: "dance", errors, },
    dance,
    event: self.event(),
    categories: self.menu(
      "SELECT id, name FROM categories ORDER BY \"order\"",
      [],
    ),
    alike: self.categories_alike(),
  }
}

///|
fn Site::dance_new(self : Site, page : Page) -> Page raise {
  page.showing(dance_page(self, self.dance_form(None, @rows.Row::blank())))
}

///|
/// The form of a dance. Lists of solos link to the dance that a heat is on, which may be a hidden copy
/// of one, or a multi-dance or a part of it.
fn Site::dance_edit(self : Site, page : Page, id : Int64) -> Answer raise {
  let dance : @rows.Dance = find(self.db, id)
  let whole = if hidden(dance) {
    self.multi_dance(dance.name).unwrap_or(dance)
  } else {
    dance
  }
  if whole.heat_length is Some(_) {
    return self.redirect("\{self.multi_dance_path(whole.id)}/edit")
  }
  if whole.id != id {
    return self.redirect(self.edit_dance_path(whole.id))
  }
  page.showing(dance_page(self, self.dance_form(Some(id), dance))).answer(self)
}

///|
/// The dance as the form has it.
fn change_dance(was : @rows.Dance, form : @web.Fields) -> @rows.Dance {
  let int = (field, was : Int64?) => form.int(field).unwrap_or(was)
  {
    ..was,
    name: form.text("name").map(@web.strip).unwrap_or(was.name),
    closed_category_id: int("closed_category_id", was.closed_category_id),
    open_category_id: int("open_category_id", was.open_category_id),
    solo_category_id: int("solo_category_id", was.solo_category_id),
    limit: int("limit", was.limit),
    cost_override: match form.text("cost_override") {
      Some(typed) => @db.cast_money(typed)
      None => was.cost_override
    },
  }
}

///|
fn Site::dance_create(
  self : Site,
  page : Page,
  form : @web.Fields,
) -> Answer raise {
  let last = self.db.value("SELECT max(\"order\") FROM dances", []).int()
  let dance = {
    ..change_dance(@rows.Row::blank(), form),
    order: Some(last.unwrap_or(0) + 1),
  }
  let errors = self.dance_errors(dance)
  if !errors.is_empty() {
    let form = self.dance_form(None, dance, errors~)
    return page.showing(dance_page(self, form)).answer(self, status=422)
  }
  ignore(self.db.transaction(() => @rows.insert(self.db, dance)))
  self.redirect(
    self.dances_path(),
    notice="\{dance.name} was successfully created.",
  )
}

///|
/// The hidden copies of a dance that isn't a multi-dance.
fn Site::hidden_copies(
  self : Site,
  dance : @rows.Dance,
) -> Array[@rows.Dance] raise {
  if hidden(dance) || dance.heat_length is Some(_) {
    return []
  }
  @rows.select(
    self.db,
    "WHERE name = ? AND \"order\" < 0 AND heat_length IS NULL ORDER BY id",
    [Text(dance.name)],
  )
}

///|
/// Saves a dance. Its copies have categories of their own, but not a name, price or limit.
fn Site::dance_update(
  self : Site,
  page : Page,
  id : Int64,
  form : @web.Fields,
) -> Answer raise {
  let was : @rows.Dance = find(self.db, id)
  let dance = change_dance(was, form)
  let errors = self.dance_errors(dance)
  if !errors.is_empty() {
    let form = self.dance_form(Some(id), dance, errors~)
    return page.showing(dance_page(self, form)).answer(self, status=422)
  }
  self.db.transaction(() => {
    let copies = self.hidden_copies(was)
    ignore(@rows.update(self.db, was, dance))
    for copy in copies {
      ignore(
        @rows.update(self.db, copy, {
          ..copy,
          name: changed_to(copy.name, was.name, dance.name),
          cost_override: changed_to(
            copy.cost_override,
            was.cost_override,
            dance.cost_override,
          ),
          limit: changed_to(copy.limit, was.limit, dance.limit),
        }),
      )
    }
  })
  self.redirect(
    self.dances_path(),
    notice="\{dance.name} was successfully updated.",
  )
}

///|
/// Removes a dance, its copies, and everyone's heats of it.
fn Site::dance_destroy(self : Site, id : Int64) -> Answer raise {
  let dance : @rows.Dance = find(self.db, id)
  self.remove_dance(dance, self.hidden_copies(dance))
}

///|
/// The page that arranges the dances as the entry form shows them.
fn Site::dances_form(self : Site, page : Page) -> Page raise {
  let columns = self.db.value("SELECT max(col) FROM dances", []).int()
  page.showing(
    dances_form(self, page, self.single_dances(), columns.unwrap_or(4)),
  )
}

///|
fn Site::arrange_dances(self : Site, params : @web.Params) -> Answer raise {
  if params.get("commit") == Some("Reset") {
    self.db.exec("UPDATE dances SET \"row\" = NULL, col = NULL", [])
    return self.redirect(self.dances_form_path(), notice="Form reset.")
  }
  let places = params.expect("dance")
  self.db.transaction(() => {
    for key in places.keys() {
      let dance : @rows.Dance = find(self.db, @web.cast_int(key).unwrap_or(-1))
      let at = name => places.under(key).int(name).unwrap_or(None).unwrap_or(0)
      ignore(
        @rows.update(self.db, dance, {
          ..dance,
          row: Some(at("row")),
          col: Some(at("col")),
        }),
      )
    }
  })
  { response: @web.Response::text("Dance form updated"), broadcasts: [], }
}

///|
/// How often someone's in heats of a dance.
priv struct OnFloor {
  id : Int64
  name : String
  category : String
  leads : Int64
  follows : Int64
  /// Whether they have a limit.
  limited : Bool
}

///|
fn OnFloor::total(self : OnFloor) -> Int64 {
  self.leads + self.follows
}

///|
/// A dance's page of who's in its heats, against its limit.
priv struct DanceHeats {
  dance : @rows.Dance
  people : Array[OnFloor]
  limit : Int64?
  entries : Int64
  heats : Int64
  sizes : Array[Int64]
  /// Whether closed and open are counted apart.
  by_category : Bool
  /// Whether any dance has a limit of its own.
  own : Bool
}

///|
/// Rails' `effective_limit`.
fn limit_for(event : @rows.Event, dance : @rows.Dance) -> Int64? {
  if dance.semi_finals {
    Some(1)
  } else {
    match dance.limit {
      Some(limit) => Some(limit)
      None => event.dance_limit
    }
  }
}

///|
/// How many are at the limit, or over it.
fn DanceHeats::at_limit(
  self : DanceHeats,
  limit : Int64,
  over~ : Bool,
) -> Int32 {
  self.people
  .filter(p => {
    p.limited && (if over { p.total() > limit } else { p.total() == limit })
  })
  .length()
}

///|
/// How a count is next to the limit: the row's color, the text's, and a word for it.
fn limit_colors(
  count : Int64,
  limit : Int64?,
  index : Int32,
) -> (String, String, (String, String)?) {
  match limit {
    Some(limit) if count > limit =>
      (
        "bg-red-50 hover:bg-red-100",
        "text-red-600",
        Some(("OVER", "bg-red-100 text-red-700")),
      )
    Some(limit) if count == limit =>
      (
        "bg-yellow-50 hover:bg-yellow-100",
        "text-orange-600",
        Some(("AT LIMIT", "bg-orange-100 text-orange-700")),
      )
    _ =>
      (
        if index % 2 == 0 {
          "bg-white hover:bg-gray-50"
        } else {
          "bg-gray-50 hover:bg-gray-100"
        },
        "text-gray-900",
        None,
      )
  }
}

///|
/// To one decimal place: 33.3. A limit of none is 0.
fn percent_of(count : Int64, limit : Int64) -> String {
  if limit <= 0 {
    return "0"
  }
  let tenths = (count * 2000 + limit) / (limit * 2)
  "\{tenths / 10}.\{tenths % 10}"
}

///|
/// Whether any dance has a limit of its own.
fn Site::own_limits(self : Site) -> Bool raise {
  self.db.count("SELECT count(*) FROM dances WHERE \"limit\" IS NOT NULL", []) >
  0
}

///|
/// Who has open and closed heats of a dance, and how many: of each kind, unless they're counted together.
fn Site::floor_counts(
  self : Site,
  event : @rows.Event,
  dance : Int64,
) -> Array[OnFloor] raise {
  let together = event.heat_range_cat == Some(1)
  let any = self.own_limits()
  let people : Map[(Int64, String), OnFloor] = Map([])
  for role in ["lead", "follow"] {
    let counts = self.db.query(
      "SELECT p.id, p.name, h.category, count(*), p.type FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people p ON p.id = e.\{role}_id WHERE h.dance_id = ? AND h.category IN ('Closed', 'Open') AND h.number >= 0 GROUP BY p.id, h.category ORDER BY p.id, h.category",
      [Integer(dance)],
    )
    for r in counts {
      let id = r[0].int().unwrap_or(0)
      let category = if together {
        "Open/Closed"
      } else {
        r[2].text().unwrap_or("")
      }
      let n = r[3].int().unwrap_or(0)
      let so_far = people
        .get((id, category))
        .unwrap_or({
          id,
          name: r[1].text().unwrap_or(""),
          category,
          leads: 0,
          follows: 0,
          limited: limited(r[4].text(), any),
        })
      people[(id, category)] = if role == "lead" {
        { ..so_far, leads: so_far.leads + n, }
      } else {
        { ..so_far, follows: so_far.follows + n, }
      }
    }
  }
  people.values().to_array()
}

///|
fn Site::dance_heats(self : Site, page : Page, id : Int64) -> Page raise {
  let dance : @rows.Dance = find(self.db, id)
  let event = self.event()
  let together = event.heat_range_cat == Some(1)
  let people = self.floor_counts(event, id)
  people.sort_by((a, b) => {
    match b.total().compare(a.total()) {
      0 =>
        match a.name.lexical_compare(b.name) {
          0 => a.category.lexical_compare(b.category)
          n => n
        }
      n => n
    }
  })
  let count = what => {
    self.db.count(
      "SELECT count(\{what}) FROM heats WHERE dance_id = ? AND category IN ('Closed', 'Open')",
      [Integer(id)],
    )
  }
  let sizes = []
  for id in [dance.closed_category_id, dance.open_category_id] {
    if id is Some(id) &&
      self.db
      .value("SELECT max_heat_size FROM categories WHERE id = ?", [Integer(id)])
      .int()
      is Some(size) &&
      !sizes.contains(size) {
      sizes.push(size)
    }
  }
  page.showing(
    dance_heats(self, page, {
      dance,
      people,
      limit: limit_for(event, dance),
      entries: count("*"),
      heats: count("DISTINCT number"),
      sizes,
      own: self.own_limits(),
      by_category: !together && event.include_open && event.include_closed,
    }),
  )
}

///|
/// How many are in a part of a multi-dance, and so how many places get a trophy.
priv struct Trophies {
  part : String?
  entries : Int64
}

///|
/// The places, of three, that get one.
fn Trophies::places(self : Trophies) -> Int64 {
  if self.entries < 3 {
    self.entries
  } else {
    3
  }
}

///|
fn Site::trophies(self : Site, page : Page) -> Page raise {
  let dances : Array[@rows.Dance] = @rows.select(
    self.db,
    "WHERE \"order\" >= 1 AND heat_length >= 1 ORDER BY \"order\"",
    [],
  )
  let list = []
  for dance in dances {
    let parts = self.db
      .query(
        "SELECT l.dance_id, l.name FROM multi_levels l JOIN dances d ON d.id = l.dance_id WHERE d.name = ? ORDER BY couple_type, start_level, start_age, l.id",
        [Text(dance.name)],
      )
      .map(r => (r[0].int().unwrap_or(0), r[1].text()))
    let parts = if parts.is_empty() { [(dance.id, None)] } else { parts }
    let counted = []
    for part in parts {
      let entries = self.db.count(
        "SELECT count(*) FROM heats WHERE dance_id = ? AND category = 'Multi' AND number > 0",
        [Integer(part.0)],
      )
      if entries > 0 {
        counted.push({ part: part.1, entries, })
      }
    }
    if !counted.is_empty() {
      list.push((dance, counted))
    }
  }
  let all = list.map(d => d.1).flatten()
  let place = n => all.filter(t => t.places() >= n).length()
  page.showing(trophies_page(self, list, [place(1), place(2), place(3)]))
}
