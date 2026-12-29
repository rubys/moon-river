// The event's ages, levels and dances, each edited as a list with one to a line.

///|
/// The lines of a list, without blank ones.
fn typed_lines(text : String) -> Array[String] {
  text
  .split("\n")
  .map(line => @web.strip(line.to_owned()))
  .filter(line => line != "")
  .to_array()
}

///|
/// A table of a few rows that others refer to by place: the first level is the lowest.
priv struct Ranks {
  table : String
  /// The column with its name, and one that describes it.
  name : String
  about : String?
  /// What refers to it, which keeps a row from being taken away.
  used_by : Array[(String, String)]
}

///|
let age_ranks : Ranks = {
  table: "ages",
  name: "category",
  about: Some("description"),
  used_by: [
    ("people", "age_id"),
    ("entries", "age_id"),
    ("multi_levels", "start_age"),
    ("multi_levels", "stop_age"),
  ],
}

///|
let level_ranks : Ranks = {
  table: "levels",
  name: "name",
  about: None,
  used_by: [
    ("people", "level_id"),
    ("entries", "level_id"),
    ("multi_levels", "start_level"),
    ("multi_levels", "stop_level"),
  ],
}

///|
/// Where each of `old` is in `new`, by its place in both. One that isn't in the new list was renamed, if what's in its
/// place now wasn't there before; or else it's gone.
fn moved_to(old : Array[String], new : Array[String]) -> Array[Int32?] {
  old.mapi((i, name) => {
    match new.search(name) {
      Some(at) => Some(at)
      None if i < new.length() && !old.contains(new[i]) => Some(i)
      None => None
    }
  })
}

///|
/// Makes the table what the list says. Whoever has an age or a level keeps it, wherever it is in the list now. Returns
/// the names of those that can't go, because someone has them; then nothing has changed.
fn Site::set_ranks(
  self : Site,
  ranks : Ranks,
  new : Array[(String, String?)],
) -> Array[String] raise {
  let about = ranks.about.unwrap_or("NULL")
  let old = self.db
    .query(
      "SELECT id, \{ranks.name}, \{about} FROM \{ranks.table} ORDER BY id",
      [],
    )
    .map(r => (r[0].int().unwrap_or(0), r[1].text().unwrap_or(""), r[2].text()))
  let to = moved_to(old.map(o => o.1), new.map(n => n.0))
  let used = (id : Int64) => {
    for by in ranks.used_by {
      let (table, column) = by
      if self.db.count("SELECT count(*) FROM \{table} WHERE \{column} = ?", [
          Integer(id),
        ]) >
        0 {
        return true
      }
    }
    false
  }
  let stuck = []
  for i, o in old {
    if to[i] is None && used(o.0) {
      stuck.push(o.1)
    }
  }
  if !stuck.is_empty() {
    return stuck
  }
  let last = old.last().map(o => o.0).unwrap_or(0)
  let id_at = (i : Int32) => {
    if i < old.length() {
      old[i].0
    } else {
      last + (i - old.length() + 1).to_int64()
    }
  }
  let now = @db.Text((self.db.now)())
  self.db.transaction(() => {
    for i, n in new {
      let (name, says) = n
      let named = if ranks.about is Some(_) { [@db.opt_text(says)] } else { [] }
      if i >= old.length() {
        let (column, value) = match ranks.about {
          Some(about) => (", \{about}", ", ?")
          None => ("", "")
        }
        self.db.exec(
          "INSERT INTO \{ranks.table} (id, created_at, updated_at, \{ranks.name}\{column}) VALUES (?, ?, ?, ?\{value})",
          [Integer(id_at(i)), now, now, Text(name), ..named],
        )
      } else if old[i].1 != name || (ranks.about is Some(_) && old[i].2 != says) {
        let also = ranks.about.map(about => ", \{about} = ?").unwrap_or("")
        self.db.exec(
          "UPDATE \{ranks.table} SET updated_at = ?, \{ranks.name} = ?\{also} WHERE id = ?",
          [now, Text(name), ..named, Integer(old[i].0)],
        )
      }
    }
    // All at once, as two can change places.
    let moves = []
    let gone = []
    for i, o in old {
      match to[i] {
        Some(at) => if at != i { moves.push((o.0, id_at(at))) }
        None => gone.push(o.0)
      }
    }
    let given = if ranks.table == "ages" {
      ("age_costs", "age_id")
    } else {
      ("events", "solo_level_id")
    }
    for id in gone {
      if ranks.table == "ages" {
        self.db.exec("DELETE FROM age_costs WHERE age_id = ?", [Integer(id)])
      } else {
        self.db.exec(
          "UPDATE events SET solo_level_id = NULL WHERE solo_level_id = ?",
          [Integer(id)],
        )
      }
    }
    if !moves.is_empty() {
      let cases = moves.map(m => "WHEN \{m.0} THEN \{m.1}").join(" ")
      let ids = moves.map(m => m.0.to_string()).join(", ")
      for by in [..ranks.used_by, given] {
        let (table, column) = by
        self.db.exec(
          "UPDATE \{table} SET \{column} = CASE \{column} \{cases} END, updated_at = ? WHERE \{column} IN (\{ids})",
          [now],
        )
      }
    }
    for i in new.length()..<old.length() {
      self.db.exec("DELETE FROM \{ranks.table} WHERE id = ?", [
        Integer(old[i].0),
      ])
    }
  })
  []
}

///|
/// The list as it is.
fn Site::list_text(self : Site, name : String) -> String raise {
  let rows = match name {
    "ages" =>
      self.db.query(
        "SELECT coalesce(category, '') || ': ' || coalesce(description, '') FROM ages ORDER BY id",
        [],
      )
    "levels" => self.db.query("SELECT name FROM levels ORDER BY id", [])
    _ =>
      self.db.query(
        "SELECT name FROM dances WHERE heat_length IS NULL AND \"order\" >= 0 ORDER BY \"order\"",
        [],
      )
  }
  rows.map(r => r[0].text().unwrap_or("")).join("\n")
}

///|
fn Site::list_page(
  self : Site,
  page : Page,
  name : String,
  text~ : String? = None,
) -> Page raise {
  let text = match text {
    Some(text) => text
    None => self.list_text(name)
  }
  page.showing(settings_list(self, page, name, text))
}

///|
/// Saves a list, or shows it again as it was typed with why it can't be.
fn Site::save_list(
  self : Site,
  page : Page,
  name : String,
  text : String,
) -> Answer raise {
  let refuse = why => {
    let page = { ..page, notice: Some(why), }
    self.list_page(page, name, text=Some(text)).answer(self, status=422)
  }
  let mut told = false
  let why = if name == "dances" {
    let (scored, why) = self.set_dances(text)
    told = scored
    why
  } else {
    self.set_lines(name, typed_lines(text))
  }
  if why is Some(why) {
    return refuse(why)
  }
  {
    ..self.redirect(
      self.settings_path("Advanced"),
      notice="\{@web.humanize(name)} successfully updated.",
    ),
    broadcasts: if told {
      [self.score_update()]
    } else {
      []
    },
  }
}

///|
/// Saves the ages or the levels. Returns why not, if they can't be.
fn Site::set_lines(
  self : Site,
  name : String,
  lines : Array[String],
) -> String? raise {
  if lines.is_empty() {
    return Some("There has to be at least one.")
  }
  let new = lines.map(line => {
    if name == "levels" {
      (line, None)
    } else {
      let (category, says) = @web.cut(line, ":")
      (@web.strip(category), says.map(@web.strip))
    }
  })
  for i, n in new {
    if new.iter().take(i).any(o => o.0 == n.0) {
      return Some("\{n.0} is there twice.")
    }
  }
  match
    self.set_ranks(if name == "ages" { age_ranks } else { level_ranks }, new) {
    [] => None
    stuck =>
      Some(
        "Not saved, as there are people or entries with \{stuck.join(", ")}. Change those first.",
      )
  }
}

///|
/// The names in a list of dances: on lines of their own, or with commas or wide spaces between them, and without what a list might have before each.
fn dance_names(text : String, known : Array[String]) -> Array[String] {
  let names = []
  let add = name => if name != "" && !names.contains(name) { names.push(name) }
  for line in text.replace_all(old="\r", new="\n").split("\n") {
    // One that's there already may have any of those in its name.
    let whole = @web.strip(line.to_owned())
    if known.iter().find_first(k => @web.strip(k) == whole) is Some(name) {
      add(name)
      continue
    }
    for
      part in whole
      .replace_all(old="\t", new="\n")
      .replace_all(old=",", new="\n")
      .replace_all(old="  ", new="\n")
      .split("\n") {
      let name = @web.strip(
        part.trim_start(chars=" -*•·.:;#+()[]\"'/&").to_owned(),
      )
      add(known.iter().find_first(k => @web.strip(k) == name).unwrap_or(name))
    }
  }
  names
}

///|
/// Makes the event's dances those in a list, in its order. Multi-dances aren't in it, and stay. A dance's hidden copies go
/// when it does. Returns whether scores went with them, or why it can't be done.
fn Site::set_dances(self : Site, text : String) -> (Bool, String?) raise {
  let all : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY \"order\"", [])
  let multis = all.filter(d => d.heat_length is Some(_) && !hidden(d))
  let single = all.filter(d => d.heat_length is None)
  let shown = single.filter(d => !hidden(d))
  let names = dance_names(text, shown.map(d => d.name))
  if names.iter().find_first(n => multis.iter().any(m => m.name == n))
    is Some(name) {
    return (false, Some("There's a multi-dance called \{name} already."))
  }
  let places = shown.map(d => d.order.unwrap_or(0))
  let mut last = all.last().bind(d => d.order).unwrap_or(0)
  if last < 0 {
    last = 0
  }
  self.db.transaction(() => {
    let gone = single
      .filter(d => {
        !names.contains(d.name) && shown.iter().any(s => s.name == d.name)
      })
      .map(d => d.id)
    let scored = destroy(self.db, "dances", gone)
    for i, name in names {
      let order = if i < places.length() {
        places[i]
      } else {
        last += 1
        last
      }
      match shown.iter().find_first(d => d.name == name) {
        Some(dance) =>
          ignore(@rows.update(self.db, dance, { ..dance, order: Some(order), }))
        None => {
          let new : @rows.Dance = @rows.Row::blank()
          ignore(@rows.insert(self.db, { ..new, name, order: Some(order), }))
        }
      }
    }
    (scored, None)
  })
}

///|
/// After an event stops having closed heats, or open ones: those there are become the other.
fn Site::reset_heats(self : Site, from : String, to : String) -> Answer raise {
  let count = self.db.count("SELECT count(*) FROM heats WHERE category = ?", [
    Text(from),
  ])
  self.db.exec("UPDATE heats SET category = ? WHERE category = ?", [
    Text(to),
    Text(from),
  ])
  self.redirect(
    self.settings_path("Advanced"),
    notice="\{count} \{if count == 1 { "heat" } else { "heats" }} reset to \{to.to_lower()}.",
  )
}

///|
/// Every score goes, as after trying out how judging works.
fn Site::reset_scores(self : Site) -> Answer raise {
  self.db.exec("DELETE FROM scores", [])
  self.redirect(
    self.settings_path("Advanced"),
    notice="Scores were successfully reset.",
  )
}
