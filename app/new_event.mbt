// A studio's owner makes a new event. The admin's machine has this page, as it has the index (server/create.mbt). What may be made is
// decided here, and nothing is changed.

///|
/// An event that's to be.
pub(all) struct NewEvent {
  year : Int64
  /// The studio's, and its number in the index.
  place : String
  location : Int64
  /// Its own part of the address, as showcase makes it from the name.
  key : String
  name : String
  /// As the index has it: a day, or from one to another.
  date : String
}

///|
/// Why it can't be made, for whoever asks.
pub(all) suberror Unmade {
  Unmade(String)
}

///|
/// What an address has for a name: what's before a comma, in small letters, and what's neither a letter nor a digit as a dash.
fn key_for(name : String) -> String {
  let key = StringBuilder()
  let mut gap = false
  for c in @web.cut(name.to_lower(), ",").0 {
    if c is ('a'..<='z' | '0'..<='9') {
      if gap && !key.is_empty() {
        key.write_char('-')
      }
      gap = false
      key.write_char(c)
    } else {
      gap = true
    }
  }
  if key.is_empty() {
    // Such as one that's in Japanese.
    "event"
  } else {
    key.to_string()
  }
}

///|
/// The day in a form, if it's one that there is.
fn day_of(text : String) -> Int64? {
  guard text.length() == 10 && text[4] == '-' && text[7] == '-' else {
    return None
  }
  let part = (from : Int32, to : Int32) => {
    let digits = text[from:to].to_owned()
    if digits.iter().all(c => c is ('0'..<='9')) {
      @web.cast_int(digits).map(n => n.to_int())
    } else {
      None
    }
  }
  match (part(0, 4), part(5, 7), part(8, 10)) {
    (Some(y), Some(m), Some(d)) if day_text(y, m, d) is Some(_) =>
      Some(y.to_int64())
    _ => None
  }
}

///|
/// The studio by this key: its number, and its name.
pub fn studio_by(index : @db.Db, key : String) -> (Int64, String)? raise {
  match
    index.query("SELECT id, name FROM locations WHERE key = ?", [Text(key)]) {
    [[Integer(id), Text(name)], ..] => Some((id, name))
    _ => None
  }
}

///|
/// Whether someone may make events for a studio and say who may use them, as in showcase: who owns it, or one that it's a sister of, and who may do everything.
pub fn runs_studio(
  index : @db.Db,
  user : String,
  studio : String,
) -> Bool raise {
  owned(index, user).contains(studio) ||
  sites(index, user).unwrap_or("").split(",").any(site => site == "index")
}

///|
/// What's asked for, if it can be made. `this_year`: an event is soon, or was not long ago.
pub fn NewEvent::of(
  index : @db.Db,
  key : String,
  params : @web.Params,
  this_year : Int64,
) -> NewEvent raise {
  guard studio_by(index, key) is Some((location, _)) else {
    raise Unmade("There's no such studio.")
  }
  let name = @web.strip(params.get("name").unwrap_or(""))
  if name == "" {
    raise Unmade("Name can't be blank.")
  }
  if name.length() > 100 || name.iter().any(c => c < ' ') {
    raise Unmade("That name is too long, or has something odd in it.")
  }
  let from = params.get("start_date").unwrap_or("")
  let to = params.get("end_date").unwrap_or("")
  guard day_of(from) is Some(year) else {
    raise Unmade("Start date has to be a day.")
  }
  if year < this_year - 1 || year > this_year + 5 {
    raise Unmade("Is \{year} the right year?")
  }
  if to != "" && day_of(to) is None {
    raise Unmade("End date has to be a day.")
  }
  if to != "" && to.lexical_compare(from) < 0 {
    raise Unmade("End date is before start date.")
  }
  let own = key_for(name)
  let there = index.query(
    "SELECT key, name FROM showcases WHERE location_id = ? AND year = ?",
    [Integer(location), Integer(year)],
  )
  for row in there {
    guard row is [Text(key), Text(other)] else { continue }
    if key == own || other.to_lower() == name.to_lower() {
      raise Unmade(
        "There's an event in \{year} by that name, or one that's nearly the same, already.",
      )
    }
  }
  // Its address and its database's name would change, and nothing can do that yet.
  if there is [[Text("showcase"), _]] {
    raise Unmade(
      "Your event in \{year} is called Showcase, and a second one would change its address. Please ask for help with this one.",
    )
  }
  {
    year,
    place: key,
    location,
    key: own,
    name,
    date: if to == "" || to == from {
      from
    } else {
      "\{from} - \{to}"
    },
  }
}

///|
/// Where it will be: 2027/boston/spring-fling, or 2027/boston if it's called Showcase and is the only one.
pub fn NewEvent::path(self : NewEvent, index : @db.Db) -> String raise {
  let others = index.count(
    "SELECT count(*) FROM showcases WHERE location_id = ? AND year = ? AND key <> ?",
    [Integer(self.location), Integer(self.year), Text(self.key)],
  )
  if self.key == "showcase" && others == 0 {
    "\{self.year}/\{self.place}"
  } else {
    "\{self.year}/\{self.place}/\{self.key}"
  }
}

///|
/// The page that asks for it, with what was given and what's wrong with that.
pub fn new_event_page(
  index : @db.Db,
  key : String,
  studio : String,
  params : @web.Params,
  problem : String?,
) -> @web.Html raise {
  let given = name => params.get(name).unwrap_or("")
  plain_page(
    "New event",
    event_new(
      studio,
      key,
      given("name"),
      given("start_date"),
      given("end_date"),
      problem,
      events_in(index).filter(event => event.place.key == key),
    ),
  )
}
