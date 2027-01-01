// The pages about all the events: a map with the studios, the events of a studio or a year, and all of them.
// They're for anyone, and only read the index.

///|
/// Where events are held: a row of `locations`.
pub(all) struct Place {
  key : String
  name : String
  /// Latitude and longitude, in degrees.
  at : (Double, Double)?
  locale : String?
  logo : String?
}

///|
/// An event in the index.
pub(all) struct Held {
  year : Int64
  place : Place
  /// 2025/boston, or 2025/boston/spring where a place has several in a year or gives its one a name.
  path : String
  /// Its own name, if the path has one for it.
  name : String?
  date : String?
}

///|
fn some_text(value : @db.Value) -> String? {
  match value {
    Text(text) if text != "" => Some(text)
    _ => None
  }
}

///|
fn place_of(row : ArrayView[@db.Value]) -> Place? {
  guard row is [Text(key), Text(name), latitude, longitude, locale, logo] else {
    return None
  }
  let number = (value : @db.Value) => {
    match value {
      Real(x) => Some(x)
      Integer(n) => Some(n.to_double())
      _ => None
    }
  }
  let at = match (number(latitude), number(longitude)) {
    (Some(latitude), Some(longitude)) => Some((latitude, longitude))
    _ => None
  }
  Some({ key, name, at, locale: some_text(locale), logo: some_text(logo), })
}

///|
const PLACE = "l.key, l.name, l.latitude, l.longitude, l.locale, l.logo"

///|
/// Every event in the index: the latest year first, then by place, and in their own order there.
pub fn events_in(index : @db.Db) -> Array[Held] raise {
  let rows = index.query(
    "SELECT s.year, s.key, s.name, s.date, (SELECT count(*) FROM showcases o WHERE o.year = s.year AND o.location_id = l.id), \{PLACE} FROM showcases s JOIN locations l ON l.id = s.location_id ORDER BY s.year DESC, l.key, s.\"order\", s.id",
    [],
  )
  let events = []
  for row in rows {
    guard row is [Integer(year), Text(key), name, date, count, .. place] &&
      place_of(place) is Some(place) else {
      continue
    }
    let alone = key == "showcase" && count is Integer(1)
    let path = "\{year}/\{place.key}"
    events.push({
      year,
      place,
      path: if alone {
        path
      } else {
        "\{path}/\{key}"
      },
      name: if alone {
        None
      } else {
        Some(some_text(name).unwrap_or(key))
      },
      date: some_text(date),
    })
  }
  events
}

///|
fn places_in(index : @db.Db) -> Array[Place] raise {
  index
  .query("SELECT \{PLACE} FROM locations l", [])
  .filter_map(row => place_of(row))
}

///|
/// All that the index has for these pages, as text: when it's the same, so are they.
pub fn shown_of(index : @db.Db) -> String raise {
  let said = StringBuilder()
  for
    sql in [
      "SELECT json_array(l.id, \{PLACE}) FROM locations l ORDER BY l.id",
      "SELECT json_array(id, year, key, name, location_id, \"order\", date) FROM showcases ORDER BY id",
    ] {
    for row in index.query(sql, []) {
      if row is [Text(text)] {
        said..write_string(text).write_char('\n')
      }
    }
  }
  said.to_string()
}

///|
/// All that the index says, as text, but for passwords and how to reach people.
pub fn said_in(index : @db.Db) -> String raise {
  let said = StringBuilder()
  said.write_string(shown_of(index))
  for
    sql in [
      "SELECT json_array(id, user_id, sisters, trust_level) FROM locations ORDER BY id",
      "SELECT json_array(id, host_id) FROM showcases ORDER BY id", "SELECT json_array(id, userid, sites) FROM users ORDER BY id",
    ] {
    for row in index.query(sql, []) {
      if row is [Text(text)] {
        said..write_string(text).write_char('\n')
      }
    }
  }
  said.to_string()
}

///|
/// Whether this is the index and not an event.
pub fn Site::is_index(self : Site) -> Bool {
  self.name == "index"
}

///|
fn Site::demo_path(self : Site) -> String {
  self.demo.unwrap_or("https://smooth.fly.dev/showcase/demo/")
}

///|
fn Site::studio_events_path(self : Site, key : String) -> String {
  "\{self.root}/studios/\{key}/"
}

///|
fn Site::map_path(self : Site) -> String {
  "\{self.root}/studios/"
}

///|
/// The logo's link: an event's front page, or the map.
fn Site::home_link(self : Site) -> @web.Html {
  if self.is_index() {
    @web.tag("a", [("href", Some(self.map_path()))])
  } else {
    @web.tag("a", [("rel", Some("home")), ("href", Some(self.home_path()))])
  }
}

///|
/// Where the arrow keys, and a swipe, go.
priv struct Around {
  up : String
  before : String?
  after : String?
}

///|
/// The names in columns of about the same height, and then read across: a row at a time.
fn[T] in_columns(items : Array[T], columns : Int32) -> Array[Array[T?]] {
  let rows = (items.length() + columns - 1) / columns
  let full = if items.length() % columns == 0 {
    columns
  } else {
    items.length() % columns
  }
  Array::makei(rows, row => {
    Array::makei(columns, column => {
      // Those before it in columns that are full, and in the ones that are one shorter.
      let start = column * rows - @cmp.maximum(column - full, 0)
      let height = if column < full { rows } else { rows - 1 }
      if row < height {
        Some(items[start + row])
      } else {
        None
      }
    })
  })
}

///|
/// A year of a list, and its places by name, with what's held there.
priv struct Year {
  year : Int64
  places : Array[(Place, Array[Held])]
}

///|
fn by_year(events : Array[Held]) -> Array[Year] {
  let years : Array[Year] = []
  for event in events {
    if years.last() is Some(last) && last.year == event.year {
      if last.places.last() is Some((place, held)) &&
        place.key == event.place.key {
        held.push(event)
      } else {
        last.places.push((event.place, [event]))
      }
    } else {
      years.push({ year: event.year, places: [(event.place, [event])], })
    }
  }
  for year in years {
    year.places.sort_by((a, b) => {
      match a.0.name.lexical_compare(b.0.name) {
        0 => a.0.key.lexical_compare(b.0.key)
        n => n
      }
    })
  }
  years
}

///|
fn Year::count(self : Year) -> Int32 {
  self.places.fold(init=0, (n, place) => n + place.1.length())
}

///|
/// Whether it's a day, or from one to another, as the settings save it. Older ones are in words.
fn is_dated(date : String) -> Bool {
  let day = (text : StringView) => {
    text.length() == 10 &&
    text
    .to_owned()
    .to_array()
    .mapi((i, c) => if i is (4 | 7) { c == '-' } else { c is ('0'..<='9') })
    .all(ok => ok)
  }
  match @web.cut(date, " - ") {
    (from, Some(to)) => day(from) && day(to)
    (one, None) => day(one)
  }
}

///|
/// The pages of the index: the address, after what they all start with.
fn Site::index_route(self : Site, request : @web.Request) -> Answer raise {
  guard request.meth is ("GET" | "HEAD") else { raise NotFound }
  let rest = request.path.strip_prefix(self.root).unwrap_or(request.path)
  let parts = rest
    .split("/")
    .filter(p => p != "")
    .map(p => @web.unescape(p.to_owned(), plus=false))
    .to_array()
  let page : Page = {
    notice: None,
    font_size: None,
    cable: self.cable_url(request),
    origin: origin(request),
    bare: false,
    main: "container mx-auto mt-28 px-5 flex",
    above: None,
    body: @web.Html::empty(),
  }
  match parts {
    [] => self.redirect(self.map_path())
    ["up"] => { response: @web.Response::text("ok"), broadcasts: [], }
    ["studios"] => {
      let places = places_in(self.db)
      places.sort_by((a, b) => a.name.lexical_compare(b.name))
      page
      .showing(studios_map(self, on_maps(places), in_columns(places, 4)))
      .answer(self)
    }
    ["events"] => self.events_page(page, None, None)
    ["studios", key] => self.events_page(page, None, Some(key))
    [year] if @web.cast_int(year) is Some(n) && n.to_string() == year =>
      self.events_page(page, Some(n), None)
    [year, key] if @web.cast_int(year) is Some(n) && n.to_string() == year =>
      self.events_page(page, Some(n), Some(key))
    _ => raise NotFound
  }
}

///|
/// The events of a year, of a place, or all.
fn Site::events_page(
  self : Site,
  page : Page,
  year : Int64?,
  key : String?,
) -> Answer raise {
  let all = events_in(self.db)
  let shown = all.filter(event => {
    (match year {
      Some(year) => event.year == year
      None => true
    }) &&
    (match key {
      Some(key) => event.place.key == key
      None => true
    })
  })
  let place = match key {
    Some(key) => places_in(self.db).iter().find_first(p => p.key == key)
    None => None
  }
  // A studio may have none yet. Anything else without events isn't there.
  if shown.is_empty() && place is None {
    raise NotFound
  }
  let around = match (year, key) {
    (Some(_), Some(key)) =>
      { up: self.studio_events_path(key), before: None, after: None, }
    (Some(year), None) => {
      let link = year => "\{self.root}/\{year}/"
      let later = all.map(e => e.year).filter(y => y > year)
      let earlier = all.map(e => e.year).filter(y => y < year)
      {
        up: "\{self.root}/events/",
        // The latest comes first.
        before: earlier.get(0).map(link),
        after: later.last().map(link),
      }
    }
    _ => { up: self.map_path(), before: None, after: None, }
  }
  // Their logo, if they have the same one.
  let logos = shown.map(e => e.place.logo.unwrap_or("arthur-murray-logo.gif"))
  let site = {
    ..self,
    logo: match logos {
      [first, .. rest] if rest.iter().all(logo => logo == first) => first
      _ => self.logo
    },
    locale: match place {
      Some({ locale: Some(locale), .. }) => locale.replace_all(old="-", new="_")
      _ => self.locale
    },
  }
  page.showing(events_list(site, key, by_year(shown), around)).answer(site)
}

///|
/// The databases of the events that are this app's to run on a host: those the index has there. None if there's no
/// such host, or if it's showcase's.
pub fn events_on(index : @db.Db, host : String) -> Array[String]? raise {
  let found = index.count(
    "SELECT count(*) FROM hosts WHERE key = ? AND app = 'moon-river'",
    [Text(host)],
  )
  if found == 0 {
    return None
  }
  Some(
    index
    .query(
      "SELECT replace(s.year || '-' || l.key || CASE WHEN s.key = 'showcase' AND (SELECT count(*) FROM showcases o WHERE o.year = s.year AND o.location_id = l.id) = 1 THEN '' ELSE '-' || s.key END, '/', '-') FROM showcases s JOIN locations l ON l.id = s.location_id JOIN hosts h ON h.id = s.host_id WHERE h.key = ? AND h.app = 'moon-river'",
      [Text(host)],
    )
    .filter_map(row => if row is [Text(name)] { Some(name) } else { None }),
  )
}
