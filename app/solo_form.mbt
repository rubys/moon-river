///|
/// The form for a solo: who, as for an entry, and then the dance and the song.
priv struct SoloForm {
  who : EntryForm
  id : Int64?
  number : Double
  /// Ask for the heat's number too.
  numbered : Bool
  dances : Array[(String, String)]
  dance : Int64?
  combos : Array[(String, String)]
  combo : Int64?
  place : PlaceMenu
  floor : Floor
  song : String?
  artist : String?
  /// The song's own file, if it has one: its type.
  file : String?
  /// Whether it's called a routine.
  routine : Bool
  studio : Int64?
  /// Where to go when it's saved, if not to the person.
  next : String?
}

///|
/// Whether a formation's instructors dance too, or are only given credit.
priv enum Floor {
  NotAsked
  /// None: some do.
  Asked(Bool?)
}

///|
/// Where in the agenda a solo goes, if there's a choice.
priv enum PlaceMenu {
  Fixed
  /// A dance of the same name in each category, and which it is.
  Dances(Array[(String, String)], Int64?)
  /// The dance's own category, and those for routines.
  Categories(Array[(String, String)], Int64?)
}

///|
/// Whose studio's people a solo's are chosen from.
fn Site::solo_studio(self : Site, entry : @rows.Entry) -> Int64? raise {
  let lead : @rows.Person = find(self.db, entry.lead_id)
  let follow : @rows.Person = find(self.db, entry.follow_id)
  match lead.studio_id {
    None => follow.studio_id
    studio => studio
  }
}

///|
/// The studios of everyone in a solo.
fn Site::solo_studios(self : Site, id : Int64) -> Array[Int64] raise {
  let solo : @rows.Solo = find(self.db, id)
  self.db
  .query(
    "SELECT DISTINCT studio_id FROM people WHERE studio_id IS NOT NULL AND id IN (SELECT lead_id FROM entries e JOIN heats h ON h.entry_id = e.id WHERE h.id = ?1 UNION SELECT follow_id FROM entries e JOIN heats h ON h.entry_id = e.id WHERE h.id = ?1 UNION SELECT person_id FROM formations WHERE solo_id = ?2)",
    [Integer(solo.heat_id), Integer(id)],
  )
  .filter_map(r => r[0].int())
}

///|
/// The dances there can be solos to, by name. `all`: also the parts of those that are split.
fn Site::solo_dances(
  self : Site,
  event : @rows.Event,
  all~ : Bool,
) -> Array[(String, String)] raise {
  let dances : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY name", [])
  let whole = (d : @rows.Dance) => d.order.unwrap_or(0) >= 0
  let id_of = (d : @rows.Dance) => (d.id.to_string(), d.name)
  if !event.agenda_based_entries {
    return dances.filter(d => all || whole(d)).map(id_of)
  }
  let menu : Map[String, String] = Map([])
  for d in dances {
    if d.solo_category_id is None {
      continue
    }
    // One for them all: which category is a menu of its own.
    let d = if whole(d) {
      d
    } else {
      dances.iter().find_first(w => w.name == d.name && whole(w)).unwrap_or(d)
    }
    menu[d.id.to_string()] = d.name
  }
  menu.to_array()
}

///|
/// A menu with a dance in it, whether or not it's still offered: the browser would choose the first
/// of one without it. A part of a dance takes the place of the whole.
fn with_dance(
  menu : Array[(String, String)],
  dance : @rows.Dance,
) -> Array[(String, String)] {
  let id = dance.id.to_string()
  if menu.iter().any(m => m.0 == id) {
    menu
  } else if menu.iter().any(m => m.1 == dance.name) {
    menu.map(m => if m.1 == dance.name { (id, dance.name) } else { m })
  } else {
    [..menu, (id, dance.name)]
  }
}

///|
/// The categories there can be a choice of for a solo to `dance`. `pro`: no student is in it.
fn Site::place_menu(
  self : Site,
  event : @rows.Event,
  dance : @rows.Dance,
  own : Int64?,
  pro~ : Bool,
  asked~ : Bool = false,
) -> PlaceMenu raise {
  let agenda = agenda(self.db)
  let named = (id : Int64) => {
    agenda.categories.get(id).map(c => c.name).unwrap_or("")
  }
  let routines = self.menu(
    "SELECT id, name FROM categories WHERE routines ORDER BY id",
    [],
  )
  let choice = own is Some(_) || !routines.is_empty()
  // Asked for another dance, showcase offers its categories whatever kind of event it is.
  if event.agenda_based_entries || (asked && !choice) {
    let same = agenda.dances
      .values()
      .filter(d => d.name == dance.name)
      .filter_map(d => {
        d.solo_category_id
        .bind(id => agenda.categories.get(id))
        .map(c => (d, c))
      })
      .to_array()
    same.stable_sort_by((a, b) => {
      a.1.order.unwrap_or(0).compare(b.1.order.unwrap_or(0))
    })
    return if same.length() > 1 {
      let menu = same.map(x => (x.0.id.to_string(), x.1.name))
      let menu = if same.iter().any(x => x.0.id == dance.id) {
        menu
      } else {
        // As it is for now: a dance that's in none itself, but whose parts are.
        [
          (
            dance.id.to_string(),
            agenda.usual_category(dance.id, pro~).map(named).unwrap_or("None"),
          ),
          ..menu,
        ]
      }
      // For another dance, the first category until one is chosen.
      Dances(menu, if asked { None } else { Some(dance.id) })
    } else {
      Fixed
    }
  }
  if !choice {
    return Fixed
  }
  let usual = agenda.usual_category(dance.id, pro~)
  let menu = match usual {
    Some(id) =>
      [
        (id.to_string(), named(id)),
        ..routines.filter(r => r.0 != id.to_string()),
      ]
    // As it is for now, rather than the first routine there is.
    None => [("", "None"), ..routines]
  }
  let menu = match own {
    Some(id) if !menu.iter().any(m => m.0 == id.to_string()) =>
      [..menu, (id.to_string(), named(id))]
    _ => menu
  }
  Categories(menu, own)
}

///|
/// The category a dance's solos are in unless they're given another.
fn Agenda::usual_category(self : Agenda, dance : Int64, pro~ : Bool) -> Int64? {
  self
  .place({ number: 0, category: "Solo", dance, pro, own: None, })
  .map(part => part.category)
}

///|
/// Whether nobody in an entry is a student.
fn Site::entry_pro(self : Site, entry : Int64) -> Bool raise {
  self.db
  .value(
    "SELECT \{PRO} FROM entries e JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE e.id = ?",
    [Integer(entry)],
  )
  .bool()
}

///|
/// The song's file, if one was sent.
fn Site::song_file(self : Site, solo : Int64) -> @rows.ActiveStorageBlob? raise {
  @rows.first(
    self.db,
    "WHERE id = (SELECT blob_id FROM active_storage_attachments WHERE record_type = 'Solo' AND name = 'song_file' AND record_id = ? ORDER BY id LIMIT 1)",
    [Integer(solo)],
  )
}

///|
/// What was typed, in a form that's shown again because it couldn't be saved.
fn SoloForm::again(self : SoloForm, typed : @web.Fields?) -> SoloForm {
  guard typed is Some(typed) else { return self }
  let or = (name, was) => typed.int(name).unwrap_or(was)
  {
    ..self,
    dance: or("dance_id", self.dance),
    combo: or("combo_dance_id", self.combo),
    song: typed.text("song"),
    artist: typed.text("artist"),
  }
}

///|
fn Site::solo_new(
  self : Site,
  page : Page,
  primary : String?,
  routine : Bool,
  errors~ : Array[@web.FieldError] = [],
  typed? : @web.Fields,
) -> Page raise {
  guard primary is Some(primary) else {
    raise @web.BadRequest("primary is missing")
  }
  let person = self.primary(primary)
  let who = self.entry_form(person, None, person.studio_id, errors, solo=true)
  let dances = self.solo_dances(who.event, all=false)
  let routines = self.menu(
    "SELECT id, name FROM categories WHERE routines ORDER BY id",
    [],
  )
  let form = {
    who,
    id: None,
    number: 0,
    numbered: false,
    dances,
    dance: None,
    combos: dances,
    combo: None,
    place: if routine && !routines.is_empty() {
      Categories(routines, None)
    } else {
      Fixed
    },
    song: None,
    artist: None,
    file: None,
    floor: NotAsked,
    routine: routine && !routines.is_empty(),
    studio: None,
    next: None,
  }
  page.showing(solo_new(self, form.again(typed)))
}

///|
fn Site::solo_edit(
  self : Site,
  page : Page,
  id : Int64,
  primary : String?,
  heat : String?,
  next : String?,
  errors~ : Array[@web.FieldError] = [],
  typed? : @web.Fields,
) -> Page raise {
  let solo : @rows.Solo = find(self.db, id)
  let at : @rows.Heat = find(self.db, solo.heat_id)
  let entry : @rows.Entry = find(self.db, at.entry_id)
  let primary = match primary {
    Some(id) => Some(self.primary(id))
    None => None
  }
  let who = self.entry_edit_form(entry.id, primary, None, errors~, solo=true)
  let event = who.event
  let dance : @rows.Dance = find(self.db, at.dance_id)
  let dances = self.solo_dances(event, all=true)
  let combos = match solo.combo_dance_id {
    Some(id) => with_dance(dances, find(self.db, id))
    None => dances
  }
  let place = self.place_menu(
    event,
    dance,
    solo.category_override_id,
    pro=self.entry_pro(entry.id),
  )
  let form = {
    who,
    id: Some(id),
    number: number_of_heat(at),
    numbered: heat is Some(_) || event.locked,
    dances: with_dance(dances, dance),
    dance: Some(dance.id),
    combos,
    combo: solo.combo_dance_id,
    place,
    floor: NotAsked,
    song: solo.song,
    artist: solo.artist,
    file: self.song_file(id).map(f => f.content_type.unwrap_or("audio/mpeg")),
    routine: place is Categories(_),
    studio: self.solo_studio(entry),
    next: next.bind(own_page),
  }
  page.showing(solo_edit(self, form.again(typed)))
}

///|
/// The menu of categories for another dance, as the form's script asks for when one is chosen
/// (`dances#agenda`).
fn Site::dance_agenda(self : Site, params : @web.Params) -> Answer raise {
  let id = name => params.get(name).bind(@web.cast_int).unwrap_or(-1)
  let dance : @rows.Dance = find(self.db, id("id"))
  let event = self.event()
  if params.get("solo") != Some("true") {
    let menu = dance_places(agenda(self.db), dance)
    let update = {
      stream: "",
      action: "replace",
      target: "category-override",
      content: heat_place(if menu.length() > 1 { menu } else { [] }, None),
    }
    return { response: update.response(), broadcasts: [], }
  }
  let (own, pro) = if params.get("solo_id") is Some(_) {
    let solo : @rows.Solo = find(self.db, id("solo_id"))
    let heat : @rows.Heat = find(self.db, solo.heat_id)
    (solo.category_override_id, self.entry_pro(heat.entry_id))
  } else {
    (None, false)
  }
  let update = {
    stream: "",
    action: "replace",
    target: "category-override",
    content: solo_place(self.place_menu(event, dance, own, pro~, asked=true)),
  }
  { response: update.response(), broadcasts: [], }
}

///|
fn Site::solo_show(self : Site, page : Page, id : Int64) -> Page raise {
  page.showing(solo_show(self, page, find(self.db, id)))
}

///|
/// The song itself.
fn Site::solo_song(self : Site, id : Int64) -> Answer raise {
  guard self.storage is Some(storage) &&
    self.song_file(id) is Some(blob) &&
    stored(storage, blob.key) is Some(file) else {
    raise NotFound
  }
  {
    response: @web.Response::file(
      file,
      match blob.content_type {
        // What a browser would run is only ever a download.
        Some(kind) if kind.has_prefix("audio/") || kind.has_prefix("video/") =>
          kind
        _ => "application/octet-stream"
      },
    ).with_header(
      "Content-Disposition",
      "inline; filename*=UTF-8''\{@web.percent(blob.filename)}",
    ),
    broadcasts: [],
  }
}

///|
/// Where Active Storage keeps a file, by its key.
fn stored(storage : String, key : String) -> String? {
  if key.length() > 4 && key.iter().all(c => c is ('a'..<='z' | '0'..<='9')) {
    Some("\{storage}/\{key[:2]}/\{key[2:4]}/\{key}")
  } else {
    None
  }
}
