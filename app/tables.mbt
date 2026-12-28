///|
/// Someone at a table, or who has none yet.
priv struct Diner {
  id : Int64
  name : String
  type_ : String
  studio_id : Int64
  studio : String
  /// What says that they're at the table: for an option's, the id of their having the option.
  seat : Int64
}

///|
/// A table, with who's at it.
priv struct Laid {
  table : @rows.Table
  people : Array[Diner]
  /// How many it seats.
  size : Int64
}

///|
fn Laid::number(self : Laid) -> String {
  number_text_of(self.table.number).unwrap_or("")
}

///|
/// The studios at the table.
fn Laid::studios(self : Laid) -> Array[String] {
  studio_names(self.people)
}

///|
fn studio_names(people : Array[Diner]) -> Array[String] {
  let names = people.map(p => p.studio)
  names.sort_by((a, b) => a.lexical_compare(b))
  names.dedup()
  names
}

///|
fn Laid::name(self : Laid) -> String {
  if self.people.is_empty() {
    "Empty"
  } else {
    self.studios().join(", ")
  }
}

///|
/// Green with seats left, red with too few, and otherwise gray.
fn Laid::color(self : Laid) -> String {
  match self.people.length().to_int64().compare(self.size) {
    0 => "bg-gray-50 border-gray-300"
    n if n < 0 => "bg-green-50 border-green-600 border-2"
    _ => "bg-red-50 border-red-500 border-2"
  }
}

///|
/// Where it's drawn. The first row and column are 0 here, and 1 in the page's grid.
fn Laid::place(self : Laid) -> String? {
  match (self.table.row, self.table.col) {
    (Some(row), Some(col)) =>
      Some("grid-row:\{row + 1}; grid-column:\{col + 1}")
    _ => None
  }
}

///|
/// "Position: Row 0, Column 3", if it has one.
fn Laid::position(self : Laid) -> String? {
  match (self.table.row, self.table.col) {
    (Some(row), Some(col)) => Some("Position: Row \{row}, Column \{col}")
    _ => None
  }
}

///|
/// The option whose tables are asked for, or None for the main ones.
fn Site::table_option(self : Site, id : String?) -> @rows.Billable? raise {
  guard id is Some(id) && !blank(Some(id)) else { return None }
  let option : @rows.Billable = find(self.db, @web.cast_int(id).unwrap_or(-1))
  // Not a package.
  guard option.type_ == Some("Option") else { raise NotFound }
  Some(option)
}

///|
/// How many a table seats, if it doesn't say: as many as its option's do, or else the event's.
fn Site::usual_size(self : Site, option : @rows.Billable?) -> Int64 raise {
  [option.bind(o => o.table_size), self.event().table_size]
  .iter()
  .filter_map(n => n)
  .find_first(n => n > 0)
  .unwrap_or(10L)
}

///|
fn seats(table : @rows.Table, usual : Int64) -> Int64 {
  match table.size {
    Some(n) if n > 0 => n
    _ => usual
  }
}

///|
fn diner(r : Array[@db.Value]) -> Diner {
  let text = (v : @db.Value) => if v is Text(s) { s } else { "" }
  {
    id: r[0].int().unwrap_or(0),
    name: text(r[1]),
    type_: text(r[2]),
    studio_id: r[3].int().unwrap_or(0),
    studio: text(r[4]),
    seat: r[5].int().unwrap_or(0),
  }
}

///|
/// The tables that `tail` picks from the option's, or the main ones, with their people by studio and name.
fn Site::laid(
  self : Site,
  option : @rows.Billable?,
  order~ : String,
) -> Array[Laid] raise {
  let id = @db.opt_int(option.map(o => o.id))
  let tables : Array[@rows.Table] = @rows.select(
    self.db,
    "WHERE option_id IS ? ORDER BY \{order}",
    [id],
  )
  let at : Map[Int64, Array[Diner]] = Map([])
  let from = match option {
    None =>
      "SELECT p.id, p.name, p.type, p.studio_id, s.name, p.id, p.table_id FROM people p JOIN tables t ON t.id = p.table_id"
    Some(_) =>
      "SELECT p.id, p.name, p.type, p.studio_id, s.name, o.id, o.table_id FROM person_options o JOIN people p ON p.id = o.person_id JOIN tables t ON t.id = o.table_id"
  }
  for
    r in self.db.query(
      "\{from} LEFT JOIN studios s ON s.id = p.studio_id WHERE t.option_id IS ? ORDER BY s.name, p.name, p.id",
      [id],
    ) {
    at.get_or_init(r[6].int().unwrap_or(0), () => []).push(diner(r))
  }
  let usual = self.usual_size(option)
  tables.map(table => {
    table,
    people: at.get(table.id).unwrap_or([]),
    size: seats(table, usual),
  })
}

///|
/// Whoever has a package with the option in it, or the option itself. (`?1`.)
const HAS =
  #|(p.id IN (SELECT person_id FROM person_options WHERE option_id = ?1)
  #|  OR p.package_id IN (SELECT package_id FROM package_includes WHERE option_id = ?1))

///|
/// The person who stands for nobody, unless the event has made someone of them.
const NOBODY = "(p.id = 0 AND p.name = 'Nobody')"

///|
/// Those who are to have a table and don't, by studio and name: at an option's, all who have it, and at
/// the main ones not the event's staff. `staff`: but do include guests who were entered with them.
fn Site::without_table(
  self : Site,
  option : @rows.Billable?,
  staff~ : Bool = false,
) -> Array[Diner] raise {
  let select = "SELECT p.id, p.name, p.type, p.studio_id, s.name, p.id FROM people p LEFT JOIN studios s ON s.id = p.studio_id"
  let rows = match option {
    None =>
      self.db.query(
        "\{select} WHERE p.table_id IS NULL\{if staff { "" } else { " AND p.studio_id <> 0" }} AND p.type IN ('Student', 'Professional', 'Guest') ORDER BY s.name, p.name, p.id",
        [],
      )
    Some(option) =>
      self.db.query(
        "\{select} WHERE \{HAS} AND NOT \{NOBODY} AND p.id NOT IN (SELECT person_id FROM person_options WHERE option_id = ?1 AND table_id IS NOT NULL) ORDER BY s.name, p.name, p.id",
        [Integer(option.id)],
      )
  }
  rows.map(diner)
}

///|
/// Ids for SQL's `IN (SELECT value FROM json_each(?))`.
fn id_list(ids : Array[Int64]) -> @db.Value {
  Text("[\{ids.map(id => id.to_string()).join(",")}]")
}

///|
/// "1 table" or "2 tables".
fn counted(n : Int32, one : String, many : String) -> String {
  "\{n} \{if n == 1 { one } else { many }}"
}

///|
/// People by studio, in the order they come.
fn by_studio(people : Array[Diner]) -> Array[Array[Diner]] {
  let groups : Map[Int64, Array[Diner]] = Map([])
  for p in people {
    groups.get_or_init(p.studio_id, () => []).push(p)
  }
  groups.values().collect()
}

///|
/// The menu of studios that have someone without a table.
fn Site::studios_without_table(
  self : Site,
  option : @rows.Billable?,
) -> Array[(String, String)] raise {
  by_studio(self.without_table(option)).map(group => {
    (group[0].studio_id.to_string(), group[0].studio)
  })
}

// ---- The floor plan ----

///|
/// All of an option's tables, or the main ones.
priv struct TablesPage {
  option : @rows.Billable?
  tables : Array[Laid]
  columns : Int64
  event : Int64
  options : Array[(String, String)]
  usual : Int64
  waiting : Array[Diner]
}

///|
fn Site::option_menu(self : Site) -> Array[(String, String)] raise {
  self.menu(
    "SELECT id, name FROM billables WHERE type = 'Option' ORDER BY \"order\", name",
    [],
  )
}

///|
fn Site::floor_plan(self : Site, option : String?) -> TablesPage raise {
  let option = self.table_option(option)
  {
    option,
    tables: self.laid(option, order="\"row\", col, id"),
    columns: self.db.value("SELECT max(col) FROM tables", []).int().unwrap_or(7) +
    1,
    event: self.event().id,
    options: self.option_menu(),
    usual: self.usual_size(option),
    waiting: self.without_table(option),
  }
}

///|
fn Site::tables_index(self : Site, page : Page, option : String?) -> Page raise {
  let list = self.floor_plan(option)
  let code = @qr.encode("\{page.origin}\{self.public_tables_path(list.option)}").map(code => {
      @web.Html::raw(code.svg(module_=2))
    },
  )
  page.showing(
    tables_index(self, page, list, code.unwrap_or(@web.Html::empty())),
  )
}

///|
fn Site::arrange_tables(
  self : Site,
  page : Page,
  option : String?,
) -> Page raise {
  page.showing(tables_arrange(self, page, self.floor_plan(option)))
}

///|
/// The other tables where a studio of this one's is, which the page's script points out.
fn TablesPage::related(self : TablesPage, table : Laid) -> String {
  let here = table.people.map(p => p.studio_id)
  self.tables
  .iter()
  .filter(t => {
    t.table.id != table.table.id &&
    t.people.iter().any(p => here.contains(p.studio_id))
  })
  .map(t => t.table.id.to_string())
  .collect()
  .join(",")
}

///|
/// Saves where the tables are drawn, or forgets where all of them are.
fn Site::place_tables(self : Site, params : @web.Params) -> Answer raise {
  let option = self.table_option(params.get("option_id"))
  let of = @db.opt_int(option.map(o => o.id))
  if params.get("commit") == Some("Reset") {
    self.db.exec(
      "UPDATE tables SET \"row\" = NULL, col = NULL WHERE option_id IS ?",
      [of],
    )
    return self.redirect(
      self.tables_path(option~),
      notice="Table positions reset.",
    )
  }
  let places = params.under("table")
  let ids = places.keys().map(key => @web.cast_int(key).unwrap_or(-1))
  self.db.transaction(() => {
    let tables : Array[@rows.Table] = ids.map(id => find(self.db, id))
    // No two can be in the same place, even on their way to others.
    for table in tables {
      self.db.exec(
        "UPDATE tables SET \"row\" = NULL, col = NULL WHERE id = ?",
        [Integer(table.id)],
      )
    }
    for i, key in places.keys() {
      let at = name => {
        // The page's grid counts from 1.
        Some(places.under(key).int(name).unwrap_or(None).unwrap_or(0) - 1)
      }
      ignore(
        @rows.update(self.db, { ..tables[i], row: None, col: None, }, {
          ..tables[i],
          row: at("row"),
          col: at("col"),
        }),
      )
    }
  })
  { response: @web.Response::text("Table positions updated"), broadcasts: [], }
}

///|
/// Numbers the tables along the rows, but for those that are locked.
fn Site::renumber_tables(self : Site, option : String?) -> Answer raise {
  let option = self.table_option(option)
  self.db.transaction(() => {
    let tables : Array[@rows.Table] = @rows.select(
      self.db,
      "WHERE option_id IS ? ORDER BY \"row\" IS NULL, \"row\", col IS NULL, col, id",
      [@db.opt_int(option.map(o => o.id))],
    )
    let kept = tables.filter(t => t.locked).map(t => t.number)
    let mut number = 1L
    for table in tables {
      if table.locked {
        continue
      }
      while kept.contains(Some(number)) {
        number += 1
      }
      ignore(@rows.update(self.db, table, { ..table, number: Some(number), }))
      number += 1
    }
  })
  self.redirect(
    self.arrange_tables_path(option),
    notice="Tables have been renumbered successfully.",
  )
}

// ---- Seating ----

///|
/// Gives someone a seat. Those who have the option with their package may not have it by itself yet.
fn Site::sit(
  self : Site,
  person : Int64,
  option : Int64?,
  table : Int64,
) -> Unit raise {
  match option {
    None => self.move_to(person, Some(table))
    Some(option_id) => {
      let has : @rows.PersonOption? = @rows.first(
        self.db,
        "WHERE person_id = ? AND option_id = ? ORDER BY id",
        [Integer(person), Integer(option_id)],
      )
      match has {
        Some(has) =>
          ignore(@rows.update(self.db, has, { ..has, table_id: Some(table), }))
        None => {
          let new : @rows.PersonOption = @rows.Row::blank()
          ignore(
            @rows.insert(self.db, {
              ..new,
              person_id: person,
              option_id,
              table_id: Some(table),
            }),
          )
        }
      }
    }
  }
}

///|
/// Changes someone's main table, whatever else there is to say about their record.
fn Site::move_to(self : Site, person : Int64, table : Int64?) -> Unit raise {
  let was : @rows.Person = find(self.db, person)
  ignore(@rows.update(self.db, was, { ..was, table_id: table, }))
}

///|
/// Those among people's options that they'd have without them, as their package includes them.
fn Site::included_anyway(
  self : Site,
  having : Array[Int64],
) -> Array[Int64] raise {
  self.db
  .query(
    "SELECT o.id FROM person_options o JOIN people p ON p.id = o.person_id JOIN package_includes i ON i.package_id = p.package_id AND i.option_id = o.option_id WHERE o.id IN (SELECT value FROM json_each(?))",
    [id_list(having)],
  )
  .filter_map(r => r[0].int())
}

///|
/// Takes away the seats of those who have an option: `having` are the ids of their having it. What
/// they have with their package needn't be kept.
fn Site::unseat(self : Site, having : Array[Int64]) -> Unit raise {
  let included = self.included_anyway(having)
  ignore(destroy(self.db, "person_options", included))
  for id in having {
    if !included.contains(id) {
      let has : @rows.PersonOption = find(self.db, id)
      ignore(@rows.update(self.db, has, { ..has, table_id: None, }))
    }
  }
}

///|
/// Removes tables, and unseats those who are at them.
fn Site::remove_tables(self : Site, tables : Array[Laid]) -> Unit raise {
  for laid in tables {
    if laid.table.option_id is Some(_) {
      self.unseat(laid.people.map(p => p.seat))
    }
  }
  ignore(destroy(self.db, "tables", tables.map(t => t.table.id)))
}

///|
/// Removes the tables that aren't locked, and seats everybody who isn't at one that is.
fn Site::seat_all(self : Site, option : String?, pack~ : Bool) -> Answer raise {
  let option = self.table_option(option)
  let id = option.map(o => o.id)
  self.db.transaction(() => {
    let (locked, others) = self.locked_tables(option)
    self.db.exec(
      "UPDATE person_options SET table_id = NULL WHERE table_id IN (SELECT value FROM json_each(?))",
      [id_list(others.map(t => t.table.id))],
    )
    ignore(destroy(self.db, "tables", others.map(t => t.table.id)))
    let from = "SELECT p.id, p.studio_id FROM people p JOIN studios s ON s.id = p.studio_id WHERE NOT \{NOBODY}"
    let order = "ORDER BY s.name, p.name, p.id"
    let people = match id {
      None =>
        self.db.query(
          "\{from} AND (p.table_id IS NULL OR p.table_id NOT IN (SELECT id FROM tables)) \{order}",
          [],
        )
      Some(id) =>
        self.db.query(
          "\{from} AND \{HAS} AND p.id NOT IN (SELECT person_id FROM person_options WHERE option_id = ?1 AND table_id IS NOT NULL) \{order}",
          [Integer(id)],
        )
    }
    let guests : Array[@seating.Guest] = people.map(r => {
      id: r[0].int().unwrap_or(0),
      studio: r[1].int().unwrap_or(0),
    })
    let pairs = self.db
      .query("SELECT studio1_id, studio2_id FROM studio_pairs ORDER BY id", [])
      .map(r => (r[0].int().unwrap_or(0), r[1].int().unwrap_or(0)))
    let taken : Array[@seating.Spot] = locked.filter_map(t => {
      match (t.table.row, t.table.col) {
        (Some(row), Some(col)) =>
          Some({ row: row.to_int(), col: col.to_int(), })
        _ => None
      }
    })
    for
      new in @seating.seat(
        guests,
        pairs,
        self.usual_size(option).to_int(),
        taken,
        locked.filter_map(t => t.table.number),
        pack~,
      ) {
      let blank : @rows.Table = @rows.Row::blank()
      let table = @rows.insert(self.db, {
        ..blank,
        number: Some(new.number),
        row: Some(new.spot.row.to_int64()),
        col: Some(new.spot.col.to_int64()),
        option_id: id,
      })
      for guest in new.guests {
        self.sit(guest.id, id, table)
      }
    }
  })
  self.redirect(
    self.tables_path(option~),
    notice="Tables have been \{if pack { "packed" } else { "assigned" }} successfully.",
  )
}

///|
/// The tables that are locked, and those that aren't.
fn Site::locked_tables(
  self : Site,
  option : @rows.Billable?,
) -> (Array[Laid], Array[Laid]) raise {
  let all = self.laid(option, order="id")
  (all.filter(t => t.table.locked), all.filter(t => !t.table.locked))
}

///|
/// Removes the tables that aren't locked.
fn Site::reset_tables(self : Site, option : String?) -> Answer raise {
  let option = self.table_option(option)
  let locked = self.db.transaction(() => {
    let (locked, others) = self.locked_tables(option)
    self.remove_tables(others)
    // Those who had an option for a seat they no longer have only have it with their package again.
    if option is Some(option) {
      let left = self.db
        .query(
          "SELECT id FROM person_options WHERE option_id = ? AND table_id IS NULL",
          [Integer(option.id)],
        )
        .filter_map(r => r[0].int())
      ignore(destroy(self.db, "person_options", self.included_anyway(left)))
    }
    !locked.is_empty()
  })
  self.redirect(
    self.tables_path(option~),
    notice=if locked {
      "All unlocked tables have been deleted."
    } else {
      "All tables have been deleted."
    },
  )
}

// ---- One table ----

///|
/// The form of a table, new or not.
priv struct TableForm {
  form : @web.Form
  id : Int64?
  table : @rows.Table
  option : @rows.Billable?
  people : Array[Diner]
  studios : Array[(String, String)]
  /// How many could be added to one that's there.
  room : Int64?
  /// Whether it has the highest number, so that others can follow it.
  last : Bool
}

///|
fn Site::table_form(
  self : Site,
  id : Int64?,
  table : @rows.Table,
  option : @rows.Billable?,
  errors : Array[@web.FieldError],
) -> TableForm raise {
  let laid = self.laid(option, order="id")
  let people = laid
    .iter()
    .find_first(t => Some(t.table.id) == id)
    .map(t => t.people)
    .unwrap_or([])
  let last = laid
    .iter()
    .fold(init=0L, (most, t) => {
      let n = t.table.number.unwrap_or(0)
      if n > most {
        n
      } else {
        most
      }
    })
  let number = table.number.unwrap_or(0)
  let room = seats(table, self.usual_size(option)) - people.length().to_int64()
  {
    form: { model: "table", errors, },
    id,
    table,
    option,
    people,
    studios: self.studios_without_table(option),
    room: if id is Some(_) && room > 0 {
      Some(room)
    } else {
      None
    },
    last: if id is None {
      number > last
    } else {
      number >= last
    },
  }
}

///|
/// The option a table is for.
fn Site::option_of(self : Site, table : @rows.Table) -> @rows.Billable? raise {
  match table.option_id {
    Some(id) => Some(find(self.db, id))
    None => None
  }
}

///|
fn Site::table_new(self : Site, page : Page, option : String?) -> Page raise {
  let option = self.table_option(option)
  let blank : @rows.Table = @rows.Row::blank()
  let table = {
    ..blank,
    number: Some(self.next_table(option.map(o => o.id))),
    option_id: option.map(o => o.id),
  }
  page.showing(table_page(self, self.table_form(None, table, option, [])))
}

///|
fn Site::next_table(self : Site, option : Int64?) -> Int64 raise {
  self.db
  .value("SELECT max(number) FROM tables WHERE option_id IS ?", [
    @db.opt_int(option),
  ])
  .int()
  .unwrap_or(0) +
  1
}

///|
fn Site::table_edit(self : Site, page : Page, id : Int64) -> Page raise {
  let table : @rows.Table = find(self.db, id)
  page.showing(
    table_page(
      self,
      self.table_form(Some(id), table, self.option_of(table), []),
    ),
  )
}

///|
fn Site::table_show(self : Site, page : Page, id : Int64) -> Page raise {
  let table : @rows.Table = find(self.db, id)
  page.showing(table_show(self, page, table, self.option_of(table)))
}

///|
/// The table with what's in the form.
fn change_table(was : @rows.Table, form : @web.Fields) -> @rows.Table {
  {
    ..was,
    number: form.int("number").unwrap_or(was.number),
    size: form.int("size").unwrap_or(was.size),
    locked: match form.int("locked") {
      Some(on) => on.unwrap_or(0) != 0
      None => was.locked
    },
  }
}

///|
/// Another of the option's tables that has the number.
fn Site::table_numbered(self : Site, table : @rows.Table) -> @rows.Table? raise {
  guard table.number is Some(number) else { return None }
  @rows.first(self.db, "WHERE option_id IS ? AND number = ? AND id <> ?", [
    @db.opt_int(table.option_id),
    Integer(number),
    Integer(table.id),
  ])
}

///|
fn Site::table_create(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Answer raise {
  let form = params.expect("table")
  let option = self.table_option(
    match params.get("option_id") {
      Some(id) if !blank(Some(id)) => Some(id)
      _ => form.text("option_id")
    },
  )
  let blank : @rows.Table = @rows.Row::blank()
  let table = change_table({ ..blank, option_id: option.map(o => o.id), }, form)
  let wrong = if table.number is None {
    Some("can't be blank")
  } else if self.table_numbered(table) is Some(_) {
    Some("has already been taken")
  } else {
    None
  }
  if wrong is Some(message) {
    let form = self.table_form(None, table, option, [
      { field: "number", message, },
    ])
    return page.showing(table_page(self, form)).answer(self, status=422)
  }
  let more = self.db.transaction(() => {
    let id = @rows.insert(self.db, table)
    self.fill_table({ ..table, id, }, option, form)
  })
  self.redirect(
    self.tables_path(option~),
    notice=if more > 0 {
      "\{more + 1} tables were successfully created."
    } else {
      "Table was successfully created."
    },
  )
}

///|
/// Saves a table. If another has the number that it's given, they swap.
fn Site::table_update(
  self : Site,
  page : Page,
  id : Int64,
  params : @web.Params,
) -> Answer raise {
  let was : @rows.Table = find(self.db, id)
  let form = params.expect("table")
  let table = change_table(was, form)
  let option = self.option_of(was)
  if table.number is None {
    let form = self.table_form(Some(id), table, option, [
      { field: "number", message: "can't be blank", },
    ])
    return page.showing(table_page(self, form)).answer(self, status=422)
  }
  let other = if table.number == was.number {
    None
  } else {
    self.table_numbered(table)
  }
  let more = self.db.transaction(() => {
    if other is Some(other) {
      ignore(@rows.update(self.db, other, { ..other, number: was.number, }))
    }
    ignore(@rows.update(self.db, was, table))
    self.fill_table(table, option, form)
  })
  let mut notice = "Table was successfully updated."
  if other is Some(_) {
    notice += " Swapped numbers with Table \{number_text_of(was.number).unwrap_or("")}."
  }
  if more > 0 {
    notice += " \{more} additional tables were created."
  }
  self.redirect(self.tables_path(option~), notice~)
}

///|
/// Seats people of the studio chosen in the form, if one was, until the table's full. If the form says
/// to, those who are left and those of the studios that it's paired with get tables too. Returns how
/// many tables that made.
fn Site::fill_table(
  self : Site,
  table : @rows.Table,
  option : @rows.Billable?,
  form : @web.Fields,
) -> Int32 raise {
  guard form.int("studio_id") is Some(Some(studio)) else { return 0 }
  let id = option.map(o => o.id)
  let size = seats(table, self.usual_size(option))
  let mut at = table.id
  let mut seated = match id {
    None =>
      self.db.count("SELECT count(*) FROM people WHERE table_id = ?", [
        Integer(at),
      ])
    Some(_) =>
      self.db.count("SELECT count(*) FROM person_options WHERE table_id = ?", [
        Integer(at),
      ])
  }
  let waiting = self.without_table(option, staff=true)
  let of = studio => waiting.filter(p => p.studio_id == studio)
  if form.text("create_additional_tables") != Some("1") {
    for person in of(studio) {
      if seated >= size {
        break
      }
      self.sit(person.id, id, at)
      seated += 1
    }
    return 0
  }
  let paired = self.with_pairs(Some(studio)).filter(s => s != studio)
  paired.sort()
  paired.dedup()
  let mut made = 0
  for person in [studio, ..paired].map(of).flatten() {
    if seated >= size {
      let new : @rows.Table = @rows.Row::blank()
      at = @rows.insert(self.db, {
        ..new,
        number: Some(self.next_table(id)),
        size: table.size,
        option_id: id,
      })
      made += 1
      seated = 0
    }
    self.sit(person.id, id, at)
    seated += 1
  }
  made
}

///|
fn Site::table_destroy(self : Site, id : Int64) -> Answer raise {
  let table : @rows.Table = find(self.db, id)
  let option = self.option_of(table)
  self.db.transaction(() => {
    self.remove_tables(
      self.laid(option, order="id").filter(t => t.table.id == id),
    )
  })
  self.redirect(
    self.tables_path(option~),
    notice="Table was successfully destroyed.",
    status=303,
  )
}

// ---- One studio ----

///|
/// The tables that a studio's people are at.
priv struct StudioTables {
  id : Int64
  name : String
  option : @rows.Billable?
  tables : Array[Laid]
}

///|
fn Site::studio_seats(
  self : Site,
  id : Int64,
  option : @rows.Billable?,
) -> StudioTables raise {
  let studio : @rows.Studio = find(self.db, id)
  let tables = self
    .laid(option, order="number, id")
    .filter(t => t.people.iter().any(p => p.studio_id == id))
  for t in tables {
    t.people.sort_by((a, b) => {
      let by = a.name.lexical_compare(b.name)
      if by == 0 {
        a.id.compare(b.id)
      } else {
        by
      }
    })
  }
  { id, name: studio.name, option, tables, }
}

///|
fn Site::studio_tables(
  self : Site,
  page : Page,
  id : Int64,
  option : String?,
) -> Page raise {
  let at = self.studio_seats(id, self.table_option(option))
  // The options that someone from the studio has chosen.
  let chosen = names_by_id(
    self.db,
    "SELECT DISTINCT o.option_id, '' FROM person_options o JOIN people p ON p.id = o.person_id WHERE p.studio_id = ?",
    [Integer(id)],
  )
  let options = self
    .option_menu()
    .map(o => (o, chosen.contains(@web.cast_int(o.0).unwrap_or(0))))
  page.showing(tables_studio(self, page, at, options))
}

///|
/// Moves someone to a table, or to the one that another person's at, when they're dragged there. If that
/// person has none, they lose theirs.
fn Site::move_person(self : Site, request : @web.Request) -> Answer raise {
  let option = self.table_option(request.params.get("option_id"))
  let what = name => request.params.get(name).unwrap_or("")
  let (kind, id) = @web.cut(what("source"), "-")
  let of = (id : String?) => id.bind(@web.cast_int).unwrap_or(-1)
  if kind == "table" {
    return { response: @web.Response::text(""), broadcasts: [], }
  }
  let person : @rows.Person = find(self.db, of(id))
  let having = (person : Int64) => {
    let has : @rows.PersonOption? = match option {
      Some(option) =>
        @rows.first(
          self.db,
          "WHERE person_id = ? AND option_id = ? ORDER BY table_id IS NULL, id",
          [Integer(person), Integer(option.id)],
        )
      None => None
    }
    has
  }
  let (kind, id) = @web.cut(what("target"), "-")
  let table : @rows.Table? = if kind == "table" {
    Some(find(self.db, of(id)))
  } else {
    let other : @rows.Person = find(self.db, of(id))
    let at = if option is None {
      other.table_id
    } else {
      having(other.id).bind(has => has.table_id)
    }
    match at {
      Some(id) => Some(find(self.db, id))
      None => None
    }
  }
  if table is Some(table) && table.option_id != option.map(o => o.id) {
    raise Invalid("Table must belong to the same option")
  }
  self.db.transaction(() => {
    match (option, table) {
      (None, _) => self.move_to(person.id, table.map(t => t.id))
      (Some(option), Some(table)) =>
        match having(person.id) {
          Some(has) =>
            ignore(
              @rows.update(self.db, has, { ..has, table_id: Some(table.id), }),
            )
          None => self.sit(person.id, Some(option.id), table.id)
        }
      (Some(_), None) =>
        if having(person.id) is Some(has) && has.table_id is Some(_) {
          self.unseat([has.id])
        }
    }
  })
  let said = match table {
    Some(table) =>
      "\{person.name} moved to Table \{number_text_of(table.number).unwrap_or("")}"
    None => "\{person.name} was unseated"
  }
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return { response: @web.Response::text(said), broadcasts: [], }
  }
  let replace = (target, content) => {
    let update : Broadcast = { stream: "", action: "replace", target, content, }
    update
  }
  let list = self.studio_seats(person.studio_id.unwrap_or(0), option)
  let updates = [
    replace("notice", moved(said)),
    replace("studio-tables", studio_tables_list(self, list)),
  ]
  {
    response: {
      ..updates[0].response(),
      body: updates.map(u => u.markup()).join(""),
    },
    broadcasts: [],
  }
}

// ---- For everybody ----

///|
/// Who's at each table, for anyone to see.
fn Site::public_tables(
  self : Site,
  page : Page,
  option : String?,
  q : String?,
  search : String?,
) -> Page raise {
  let option = match option {
    Some(id) if !blank(Some(id)) =>
      Some(find(self.db, @web.cast_int(id).unwrap_or(-1)))
    _ => None
  }
  { ..page, bare: true, main: "mx-0", }.showing(
    tables_public(
      self.event(),
      option,
      self.laid(option, order="number, id"),
      q.unwrap_or(search.unwrap_or("")),
    ),
  )
}

///|
/// The address of that page as a QR code, to print.
fn Site::tables_qrcode(
  self : Site,
  page : Page,
  option : String?,
) -> Page raise {
  let option = match option {
    Some(id) if !blank(Some(id)) =>
      Some(find(self.db, @web.cast_int(id).unwrap_or(-1)))
    _ => None
  }
  let at = "\{page.origin}\{self.public_tables_path(option)}"
  guard @qr.encode(at) is Some(code) else {
    raise @web.BadRequest("too long for a QR code")
  }
  let event = self.event()
  page.showing(
    tables_qrcode(
      event,
      event.date.map(day => self.long_date(day)).unwrap_or(""),
      option,
      at,
      @web.Html::raw(code.svg()),
    ),
  )
}
