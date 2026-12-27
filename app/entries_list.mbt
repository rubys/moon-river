///|
/// Everyone's heats, or those of one dance: for a multi-dance, with how it's split.
priv struct EntriesList {
  asked : Listed
  /// The dance's name, if it's of one.
  name : String?
  /// Whether couples compete in it, so it can be split.
  multi : Bool
  track_ages : Bool
  levels : Array[(String, String)]
  ages : Array[(String, String)]
  couples : Array[Couple]
  age_names : Map[Int64, String]
  /// How the competition's split. One row if it isn't, or none if nobody's in it.
  splits : Array[SplitRow]
  /// Whether it's split at all.
  is_split : Bool
  parts : Array[@rows.MultiLevel]
  /// Whether there's a choice to be made of these.
  by_type : Bool
  by_age : Bool
}

///|
/// What the address asks for, sent along as it is.
priv struct Listed {
  dance : String?
  couple : String?
  level : String?
  age : String?
  sort : String?
}

///|
/// A menu that splits a competition, or puts it together again.
priv struct SplitMenu {
  name : String
  options : Array[(String, String)]
  value : String
}

///|
/// One part of a competition.
priv struct SplitRow {
  part : @rows.MultiLevel?
  even : Bool
  couples : Int32
  /// Of couple types. None: there's nothing to choose.
  kinds : SplitMenu?
  start_level : String
  stop_level : String
  levels : SplitMenu?
  start_age : String
  stop_age : String
  ages : SplitMenu?
}

///|
/// The choices that split by couple type. The narrow page says the last in fewer words.
fn split_kinds(whole~ : Bool, small~ : Bool) -> Array[(String, String)] {
  let last = if small {
    "Am Lead/Follow/Couple"
  } else if whole {
    "Am Lead / Am Follow / Am Couple"
  } else {
    "Pro-Am / Am Lead / Am Follow"
  }
  [
    ("", "All"),
    ("pro_am_vs_amateur", "Pro-Am vs Amateur"),
    ("amateur_lead_follow", last),
  ]
}

///|
/// The menu as the narrow page has it.
fn SplitRow::kinds_for(self : SplitRow, small~ : Bool) -> SplitMenu? {
  self.kinds.map(menu => {
    if menu.options is [_, ("pro_am_vs_amateur", _), ..] {
      { ..menu, options: split_kinds(whole=self.part is None, small~), }
    } else {
      menu
    }
  })
}

///|
/// The heats asked for, in the order asked for.
fn Site::entered(
  self : Site,
  dances : Array[Int64]?,
  asked : Listed,
  sort : String,
) -> Array[Couple] raise {
  let which = []
  let args : Array[@db.Value] = []
  if dances is Some(ids) {
    which.push("dance_id IN (SELECT value FROM json_each(?))")
    args.push(Text("[\{ids.map(i => i.to_string()).join(",")}]"))
  }
  for t in [("level_id", asked.level), ("age_id", asked.age)] {
    if t.1 is Some(id) && !@web.is_blank(id) {
      which.push("entry_id IN (SELECT id FROM entries WHERE \{t.0} = ?)")
      args.push(Integer(@web.cast_int(id).unwrap_or(0)))
    }
  }
  let which = if which.is_empty() { "1" } else { which.join(" AND ") }
  let (list, _) = couples(self.db, which, args)
  let list = list.filter(c => {
    match (asked.couple, couple_type(c.lead, c.follow)) {
      (Some("Pro-Am"), kind) => kind is ("Amateur Lead" | "Amateur Follow")
      (Some("Amateur Couple"), _) => is_student(c.lead) && is_student(c.follow)
      (Some("Professional"), kind) => kind == "Professional"
      _ => true
    }
  })
  let level = (c : Couple) => (c.entry.level_id, c.entry.age_id)
  match sort {
    "lead" =>
      list.stable_sort_by((a, b) => a.lead.name.lexical_compare(b.lead.name))
    "follow" =>
      list.stable_sort_by((a, b) => a.follow.name.lexical_compare(b.follow.name))
    "dance" => {
      let names = names_by_id(self.db, "SELECT id, name FROM dances", [])
      let name = (c : Couple) => names.get(c.heat.dance_id).unwrap_or("")
      list.stable_sort_by((a, b) => name(a).lexical_compare(name(b)))
    }
    // Students before professionals, so amateur couples come first.
    "level" => {
      let kind = (c : Couple) => {
        "\{c.lead.type_.unwrap_or("")} \{c.follow.type_.unwrap_or("")}"
      }
      list.stable_sort_by((a, b) => {
        let by_kind = kind(b).lexical_compare(kind(a))
        if by_kind != 0 {
          by_kind
        } else {
          level(a).compare(level(b))
        }
      })
    }
    "age" =>
      list.stable_sort_by((a, b) => a.entry.age_id.compare(b.entry.age_id))
    _ => ()
  }
  list
}

///|
/// The ids in a menu that are among these, and no less or more than those.
fn between(
  menu : Array[(String, String)],
  among : Array[Int64],
  from : Int64?,
  to : Int64?,
) -> Array[(String, String)] {
  menu.filter(o => {
    let id = @web.cast_int(o.0).unwrap_or(0)
    among.contains(id) && id >= from.unwrap_or(id) && id <= to.unwrap_or(id)
  })
}

///|
fn Couple::belongs(self : Couple, part : @rows.MultiLevel) -> Bool {
  divided_for(part, self.entry, self.lead, self.follow)
}

///|
/// How many couples are in heats that aren't scratched.
fn couples_in(list : Array[Couple]) -> Int32 {
  Map::from_iter(
    list.iter().filter(c => c.number() > 0).map(c => (c.entry.id, ())),
  ).length()
}

///|
/// The rows of the table of splits, with what can be done to each.
fn split_rows(
  parts : Array[@rows.MultiLevel],
  list : Array[Couple],
  levels : Array[(String, String)],
  ages : Array[(String, String)],
  by_age~ : Bool,
) -> Array[SplitRow] {
  let named = (menu : Array[(String, String)], id : Int64?) => {
    menu
    .iter()
    .find_first(o => id is Some(id) && o.0 == id.to_string())
    .map(o => o.1)
    .unwrap_or("")
  }
  let text = (id : Int64?) => number_text_of(id).unwrap_or("")
  let level_ids = list.map(c => c.entry.level_id)
  let age_ids = list.map(c => c.entry.age_id)
  if parts.is_empty() {
    if list.is_empty() {
      return []
    }
    let (low, high) = (least(level_ids), most(level_ids))
    let (young, old) = (least(age_ids), most(age_ids))
    let menu = (name, options, last) => {
      let menu = { name, options, value: text(last), }
      if options.length() > 1 {
        Some(menu)
      } else {
        None
      }
    }
    return [
      {
        part: None,
        even: true,
        couples: couples_in(list),
        kinds: Some({
          name: "couple_split",
          options: split_kinds(whole=true, small=false),
          value: "",
        }),
        start_level: named(levels, low),
        stop_level: named(levels, high),
        levels: menu("stop_level", between(levels, level_ids, low, None), high),
        start_age: named(ages, young),
        stop_age: named(ages, old),
        ages: menu("stop_age", between(ages, age_ids, young, None), old),
      },
    ]
  }
  parts.mapi((i, part) => {
    let same_kind = parts.filter(p => p.couple_type == part.couple_type)
    same_kind.stable_sort_by((a, b) => a.start_level.compare(b.start_level))
    let same = same_kind.filter(p => levels_of(p) == levels_of(part))
    let last_of_ages = same.last().map(p => p.id) == Some(part.id)
    // Parts that differ only in their couple type.
    let beside = parts.filter(p => {
      levels_of(p) == levels_of(part) &&
      ages_of(p) == ages_of(part) &&
      blank(p.couple_type) == blank(part.couple_type)
    })
    let kinds = if !blank(part.couple_type) {
      let kinds = beside.map(p => {
        let kind = p.couple_type.unwrap_or("")
        (kind, kind)
      })
      Some([("", "All"), ..kinds])
    } else if beside.length() == 1 {
      Some(split_kinds(whole=false, small=false))
    } else {
      None
    }
    let can_expand = same_kind.last().map(p => p.id) != Some(part.id)
    let can_shrink = part.start_level != part.stop_level && same.length() == 1
    let most_levels = if can_expand {
      same_kind.last().bind(p => p.stop_level)
    } else {
      part.stop_level
    }
    let here = list
      .filter(c => {
        c.belongs({
          ..part,
          start_age: None,
          stop_age: None,
          couple_type: None,
        })
      })
      .map(c => c.entry.age_id)
    let aged = part.start_age is Some(_) && part.stop_age is Some(_)
    let or_else = (a : Int64?, b : Int64?) => if a is None { b } else { a }
    let young = or_else(least(here), least(age_ids))
    let old = or_else(most(here), most(age_ids))
    let start_age = or_else(part.start_age, young)
    let stop_age = or_else(part.stop_age, old)
    let distinct = Map::from_iter(here.iter().map(a => (a, ()))).length()
    let can_split_ages = if aged {
      !last_of_ages || part.start_age != part.stop_age
    } else {
      by_age && last_of_ages && distinct > 1
    }
    {
      part: Some(part),
      even: i % 2 == 0,
      couples: couples_in(list.filter(c => c.belongs(part))),
      kinds: kinds.map(options => {
        name: "couple_split",
        options,
        value: part.couple_type.unwrap_or(""),
      }),
      start_level: named(levels, part.start_level),
      stop_level: named(levels, part.stop_level),
      levels: if can_shrink || can_expand {
        Some({
          name: "stop_level",
          options: between(levels, level_ids, part.start_level, most_levels),
          value: text(part.stop_level),
        })
      } else {
        None
      },
      start_age: named(ages, start_age),
      stop_age: named(ages, stop_age),
      ages: if can_split_ages {
        Some({
          name: "stop_age",
          options: between(
            ages,
            here,
            start_age,
            if aged && last_of_ages {
              part.stop_age
            } else {
              old
            },
          ),
          value: text(stop_age),
        })
      } else {
        None
      },
    }
  })
}

///|
fn Site::entries_index(
  self : Site,
  page : Page,
  params : @web.Params,
  dance~ : String?,
) -> Page raise {
  let asked = {
    dance,
    couple: params.get("couple"),
    level: params.get("level"),
    age: params.get("age"),
    sort: params.get("sort"),
  }
  let id = dance
    .filter(d => !@web.is_blank(d))
    .map(d => @web.cast_int(d).unwrap_or(0))
  let main : @rows.Dance? = match id {
    Some(id) => @rows.by_id(self.db, id)
    None => None
  }
  let dances = match (main, id) {
    (Some(main), _) => {
      let same : Array[@rows.Dance] = @rows.select(self.db, "WHERE name = ?", [
        Text(main.name),
      ])
      Some(same.map(d => d.id))
    }
    (None, Some(id)) => Some([id])
    (None, None) => None
  }
  let multi = match main {
    Some(main) =>
      main.heat_length.unwrap_or(0) > 0 || !self.children(main.id).is_empty()
    None => false
  }
  let sort = match asked.sort {
    Some(sort) if !@web.is_blank(sort) => sort
    _ => if multi { "level" } else { "" }
  }
  let list = self.entered(dances, asked, sort)
  let event = self.event()
  let levels = self.menu("SELECT id, name FROM levels ORDER BY id", [])
  let ages = self.menu("SELECT id, description FROM ages ORDER BY id", [])
  let different = (ids : Array[Int64]) => {
    Map::from_iter(ids.iter().map(i => (i, ()))).length()
  }
  let by_age = event.track_ages && different(list.map(c => c.entry.age_id)) > 1
  let parts : Array[@rows.MultiLevel] = match main {
    Some(main) if multi =>
      @rows.select(
        self.db,
        "WHERE dance_id IN (SELECT id FROM dances WHERE name = ?) ORDER BY couple_type, start_level, start_age, id",
        [Text(main.name)],
      )
    _ => []
  }
  if !parts.is_empty() {
    let place = (c : Couple) => {
      let part = parts.search_by(p => c.belongs(p)).unwrap_or(999)
      (part, c.entry.level_id, c.entry.age_id)
    }
    list.stable_sort_by((a, b) => place(a).compare(place(b)))
  }
  let types = Map::from_iter(
    list.iter().map(c => (couple_type(c.lead, c.follow), ())),
  )
  page.showing(
    entries_index(
      self,
      page,
      {
        asked,
        name: main.map(d => d.name),
        multi,
        track_ages: event.track_ages,
        levels,
        ages,
        couples: list,
        age_names: names_by_id(self.db, "SELECT id, description FROM ages", []),
        splits: if multi {
          split_rows(parts, list, levels, ages, by_age~)
        } else {
          []
        },
        is_split: !parts.is_empty(),
        parts,
        by_type: types.length() > 1,
        by_age,
      },
      names_by_id(self.db, "SELECT id, name FROM dances", []),
    ),
  )
}

///|
/// A row of the list: its classes, and whether the leader and the follower are in the same part of the
/// competition more than once.
priv struct ListedCouple {
  couple : Couple
  class : String
  lead_again : Bool
  follow_again : Bool
}

///|
fn EntriesList::rows(self : EntriesList) -> Array[ListedCouple] {
  let times : Map[(Int32, Int64), Int32] = Map([])
  let part = (c : Couple) => {
    self.parts.search_by(p => c.belongs(p)).unwrap_or(-1)
  }
  for c in self.couples {
    if c.number() > 0 {
      for id in [c.lead.id, c.follow.id] {
        times[(part(c), id)] = times.get((part(c), id)).unwrap_or(0) + 1
      }
    }
  }
  self.couples.map(couple => {
    let part = part(couple)
    let again = (id : Int64) => {
      self.multi && id > 0 && times.get((part, id)).unwrap_or(0) > 1
    }
    let class = ["group"]
    if couple.number() < 0 {
      class.push("line-through opacity-50")
    }
    if part >= 0 {
      class.push(if part % 2 == 0 { "bg-green-50" } else { "bg-yellow-50" })
    }
    {
      couple,
      class: class.join(" "),
      lead_again: again(couple.lead.id),
      follow_again: again(couple.follow.id),
    }
  })
}

///|
/// The same list in another order.
fn Site::sorted_entries_path(
  self : Site,
  asked : Listed,
  sort : String,
) -> String {
  let query = [
    ("age", asked.age),
    ("couple", asked.couple),
    ("dance", asked.dance),
    ("level", asked.level),
    ("sort", Some(sort)),
  ]
  "\{self.entries_path()}\{query_text(query)}"
}

///|
/// The start of a form that changes how a competition is split, as soon as something's chosen.
fn Site::split_form(
  self : Site,
  asked : Listed,
  row : SplitRow,
  class? : String,
) -> @web.Html {
  let out = @web.Out::new()
  out.put(
    @web.tag("form", [
      ("data-controller", Some("auto-submit")),
      ("class", class),
      ("action", Some("\{self.entries_path()}/split_multi")),
      ("accept-charset", Some("UTF-8")),
      ("method", Some("post")),
    ]),
  )
  let first = match row.part {
    Some(part) => ("multi_level_id", Some(part.id.to_string()))
    None => ("dance_id", asked.dance)
  }
  for
    f in [
      first,
      ("dance", asked.dance),
      ("couple", asked.couple),
      ("level", asked.level),
      ("age", asked.age),
      ("sort", asked.sort),
    ] {
    out.put(
      @web.tag("input", [
        ("value", f.1),
        ("autocomplete", Some("off")),
        ("type", Some("hidden")),
        ("name", Some(f.0)),
        ("id", Some(f.0)),
      ]),
    )
  }
  out.html()
}

///|
/// A whole form with one menu in it.
fn Site::split_menu(
  self : Site,
  asked : Listed,
  row : SplitRow,
  menu : SplitMenu,
  small~ : Bool,
  class? : String,
) -> @web.Html {
  let out = @web.Out::new()
  out.put(self.split_form(asked, row, class?))
  out.put(
    @web.select_tag(
      menu.name,
      menu.options,
      Some(menu.value),
      class="shadow rounded-md border border-gray-200 outline-none px-2 py-1\{if small { " text-sm" } else { "" }}",
    ),
  )
  out.raw("</form>")
  out.html()
}

///|
/// Puts everyone in the first age, for an event that doesn't keep them. An entry that's then the same
/// as another becomes one with it.
fn Site::reset_ages(self : Site) -> Answer raise {
  let (people, entries) = self.db.transaction(() => {
    let others = table => {
      self.db.count("SELECT count(*) FROM \{table} WHERE age_id <> 1", [])
    }
    let counts = (others("people"), others("entries"))
    let now = @db.Text((self.db.now)())
    for table in ["people", "entries"] {
      self.db.exec(
        "UPDATE \{table} SET age_id = 1, updated_at = ? WHERE age_id <> 1",
        [now],
      )
    }
    let all : Array[@rows.Entry] = @rows.select(self.db, "ORDER BY id", [])
    let first = Map([])
    for entry in all {
      let who = (
        entry.level_id,
        entry.lead_id,
        entry.follow_id,
        entry.instructor_id,
      )
      match first.get(who) {
        None => first[who] = entry.id
        Some(id) => {
          self.db.exec("UPDATE heats SET entry_id = ? WHERE entry_id = ?", [
            Integer(id),
            Integer(entry.id),
          ])
          ignore(destroy(self.db, "entries", [entry.id]))
        }
      }
    }
    counts
  })
  self.redirect(
    "\{self.root}/event/settings?tab=Advanced",
    notice="\{people} \{if people == 1 { "person" } else { "people" }} and \{entries} \{if entries == 1 { "entry" } else { "entries" }} updated.",
  )
}
