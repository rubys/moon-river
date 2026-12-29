// Starting an event from another: its settings, dances, agenda, prices, studios and people, without who dances what.

///|
/// What can be copied, as the page lists it.
let clonable : Array[String] = [
  "settings", "dances", "agenda", "packages", "studios", "people", "ages", "levels",
]

///|
/// The other events that this user may copy from, by the names of their databases.
fn Site::others(self : Site, user : String?) -> Array[String] raise {
  guard self.index is Some(index) else { return [] }
  if self.auth is Some({ owner: "Demo", .. }) {
    return []
  }
  let sites = match user {
    Some(user) =>
      match
        index.value("SELECT sites FROM users WHERE userid = ?", [Text(user)]) {
        Text(sites) => Some(sites.split(",").map(s => s.to_owned()).to_array())
        _ => Some([])
      }
    // Nobody's asked who they are.
    None => None
  }
  events_in(index).filter_map(e => {
    let name = e.path.replace_all(old="/", new="-")
    let theirs = match sites {
      Some(sites) => sites.contains(e.place.name) || sites.contains("index")
      None => true
    }
    if theirs && name != self.name {
      Some(name)
    } else {
      None
    }
  })
}

///|
/// Whether nothing's been entered yet: the only studio is the event's own.
fn Site::is_new(self : Site) -> Bool raise {
  self.db.count("SELECT count(*) FROM studios WHERE name <> 'Event Staff'", []) ==
  0
}

///|
/// The page that asks what to copy, and from where.
fn Site::clone_page(self : Site, page : Page, access : Access) -> Page raise {
  page.showing(clone_page(self, page, self.others(access.user)))
}

///|
/// The settings of an event with nothing in it yet start with that.
fn Site::first_settings(
  self : Site,
  page : Page,
  access : Access,
) -> Page raise {
  let others = if self.is_new() { self.others(access.user) } else { [] }
  if !others.is_empty() {
    return {
      ..page.showing(settings_clone(self, page, others)),
      above: Some(settings_tabs("Clone")),
      main: "container mx-auto mt-10 px-5 flex",
    }
  }
  self.settings_page(page, "Description", self.event(), [])
}

///|
/// Copies a table's rows, but for some columns, which are left as they'd be in a new row. An event may be older
/// or newer than this one: what only one of them has is left out.
fn copy_rows(
  from : @db.Db,
  to : @db.Db,
  table : String,
  without~ : Array[String] = [],
) -> Unit raise {
  let columns = (db : @db.Db) => {
    db
    .query("SELECT name FROM pragma_table_info(?)", [Text(table)])
    .filter_map(r => r[0].text())
  }
  let theirs = columns(from)
  let both = columns(to).filter(c => theirs.contains(c) && !without.contains(c))
  if both.is_empty() {
    return
  }
  let list = both.map(c => "\"\{c}\"").join(", ")
  let marks = both.map(_ => "?").join(", ")
  // Names are tidied when they're typed. Older events have some from before that.
  let tidy = match table {
    "people" => tidy_name
    "studios" | "billables" | "categories" | "dances" => @web.strip
    _ => text => text
  }
  let name = both.search("name")
  for row in from.query("SELECT \{list} FROM \{table} ORDER BY id", []) {
    let row = row.mapi((i, value) => {
      match value {
        Text(text) if Some(i) == name => @db.Text(tidy(text))
        _ => value
      }
    })
    to.exec("INSERT INTO \{table} (\{list}) VALUES (\{marks})", row)
  }
}

///|
/// Copies what's asked for from another event, in place of what's here.
fn Site::clone_event(
  self : Site,
  page : Page,
  access : Access,
  params : @web.Params,
) -> Answer raise {
  let source = params.get("source").unwrap_or("")
  let refuse = why => {
    self
    .clone_page({ ..page, notice: Some(why), }, access)
    .answer(self, status=422)
  }
  guard self.others(access.user).contains(source) && self.other is Some(from) else {
    return refuse("That event can't be copied from.")
  }
  let what = clonable.filter(w => params.get(w) == Some("1"))
  let wants = w => what.contains(w)
  if what.is_empty() {
    return refuse("Nothing was chosen to copy.")
  }
  if wants("people") && !(wants("studios") && wants("levels")) {
    return refuse(
      "People can only be copied along with their studios and levels.",
    )
  }
  let db = self.db
  let scored = db.transaction(() => {
    let mut scored = false
    let clear = (table : String) => {
      let ids = db
        .query("SELECT id FROM \{table}", [])
        .filter_map(r => r[0].int())
      if destroy(db, table, ids) {
        scored = true
      }
    }
    // Everyone has one of these.
    if wants("people") || wants("studios") || wants("levels") || wants("ages") {
      clear("people")
    }
    if wants("ages") {
      db.exec("DELETE FROM age_costs", [])
      clear("ages")
      copy_rows(from, db, "ages")
    }
    if wants("levels") {
      db.exec("UPDATE events SET solo_level_id = NULL", [])
      clear("levels")
      copy_rows(from, db, "levels")
    }
    if wants("settings") {
      self.copy_settings(from)
      clear("feedbacks")
      copy_rows(from, db, "feedbacks")
    }
    if wants("packages") {
      clear("billables")
      copy_rows(from, db, "billables")
      copy_rows(from, db, "package_includes")
    }
    if wants("studios") {
      clear("studios")
      copy_rows(
        from,
        db,
        "studios",
        without=if wants("packages") {
          []
        } else {
          [
            "default_student_package_id", "default_professional_package_id", "default_guest_package_id",
          ]
        },
      )
      copy_rows(from, db, "studio_pairs")
    }
    if wants("people") {
      let without = [
        "back", "package_id", "available", "table_id", "exclude_id", "invoice_to_id",
      ]
      if !wants("ages") {
        without.push("age_id")
      }
      copy_rows(from, db, "people", without~)
      // These are other people, who are all there now.
      for column in ["exclude_id", "invoice_to_id"] {
        for
          r in (from.query(
            "SELECT \{column}, id FROM people WHERE \{column} IS NOT NULL",
            [],
          ) catch {
            // An older event has no such column.
            _ => []
          }) {
          db.exec("UPDATE people SET \{column} = ? WHERE id = ?", r)
        }
      }
      copy_rows(from, db, "judges")
    }
    if wants("agenda") {
      clear("categories")
      copy_rows(from, db, "categories", without=["day"])
    }
    if wants("dances") {
      clear("dances")
      copy_rows(
        from,
        db,
        "dances",
        without=if wants("agenda") {
          []
        } else {
          [
            "open_category_id", "closed_category_id", "solo_category_id", "multi_category_id",
            "pro_open_category_id", "pro_closed_category_id", "pro_solo_category_id",
            "pro_multi_category_id",
          ]
        },
      )
      copy_rows(from, db, "multis")
    }
    if self.event().partnerless_entries {
      self.add_nobody()
    }
    scored
  })
  {
    ..self.redirect(
      "\{self.root}/event/settings",
      notice="Cloned: \{what.join(", ")}",
    ),
    broadcasts: if scored {
      [self.score_update()]
    } else {
      []
    },
  }
}

///|
/// The other event's settings, without what makes it that event, or how far it had got.
fn Site::copy_settings(self : Site, from : @db.Db) -> Unit raise {
  let own = [
    "id", "name", "date", "theme", "current_heat", "locked", "payment_due", "solo_level_id",
    "created_at", "updated_at",
  ]
  let columns = (db : @db.Db) => {
    db
    .query("SELECT name FROM pragma_table_info('events')", [])
    .filter_map(r => r[0].text())
  }
  let theirs = columns(from)
  let both = columns(self.db).filter(c => theirs.contains(c) && !own.contains(c))
  let list = both.map(c => "\"\{c}\"").join(", ")
  guard from.query("SELECT \{list} FROM events LIMIT 1", []) is [row, ..] else {
    return
  }
  // Nothing's changed if they're the same already.
  if self.db.query("SELECT \{list} FROM events LIMIT 1", []) is [here, ..] &&
    here == row {
    return
  }
  self.db.exec(
    "UPDATE events SET \{both.map(c => "\"\{c}\" = ?").join(", ")}, updated_at = ?",
    [..row, Text((self.db.now)())],
  )
  // The level that solos start with, if it's here.
  if from.value("SELECT solo_level_id FROM events", []).int() is Some(level) {
    self.db.exec(
      "UPDATE events SET solo_level_id = (SELECT id FROM levels WHERE id = ?)",
      [Integer(level)],
    )
  }
}
