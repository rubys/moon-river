// An event's front page: what it is, who judges, and where everything else is.

///|
priv struct Front {
  name : String
  location : String
  date : String
  heats : Int64
  unscheduled : Int64
  /// Each judge, and whether they're marked as being away.
  judges : Array[(@rows.Person, Bool)]
  djs : Array[@rows.Person]
  emcees : Array[@rows.Person]
  backnums : Bool
  /// Nothing has been entered, and there are other events to copy from.
  cloneable : Bool
  around : Around
  campfire : String?
}

///|
/// The owner's events before and after this one, and their studio's page.
fn Site::around(self : Site) -> Around raise {
  let alone : Around = { up: "..", before: None, after: None, }
  guard self.index is Some(index) &&
    self.root.strip_prefix("\{self.assets}/") is Some(path) else {
    return alone
  }
  let path = path.to_owned()
  let all = events_in(index)
  guard all.iter().find_first(e => e.path == path) is Some(this) else {
    return alone
  }
  let link = (event : Held) => "\{self.assets}/\{event.path}/"
  // The earliest year first, and in each as they're listed.
  let theirs = by_year(all.filter(e => e.place.name == this.place.name))
    .rev()
    .iter()
    .flat_map(year => year.places.iter().flat_map(place => place.1.iter()))
    .collect()
  let at = theirs.search_by(e => e.path == path).unwrap_or(0)
  {
    up: "\{self.assets}/studios/\{this.place.key}",
    before: if at > 0 {
      Some(link(theirs[at - 1]))
    } else {
      None
    },
    after: theirs.get(at + 1).map(link),
  }
}

///|
/// Whether there's another event that this user may copy from.
fn Site::has_others(self : Site, user : String?) -> Bool raise {
  guard self.index is Some(index) else { return false }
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
  events_in(index)
  .iter()
  .any(e => {
    e.path.replace_all(old="/", new="-") != self.name &&
    (match sites {
      Some(sites) => sites.contains(e.place.name)
      None => true
    })
  })
}

///|
fn Site::front(self : Site, page : Page, access : Access) -> Page raise {
  let event = self.event()
  let of = type_ => {
    (
      @rows.select(self.db, "WHERE type = ? ORDER BY name, id", [Text(type_)]) :
      Array[@rows.Person])
  }
  let judges = of("Judge").map(judge => {
    let settings = judge_settings(self.db, judge.id)
    (judge, event.assign_judges > 0 && settings.id != 0 && !settings.present)
  })
  // Without a DJ, an emcee is taken to be both.
  let (djs, emcees) = match of("DJ") {
    [] => (of("Emcee"), [])
    djs => (djs, of("Emcee"))
  }
  let heats = self.db.count(
    "SELECT count(DISTINCT number) FROM heats WHERE number > 0",
    [],
  )
  let unscheduled = self.db.count(
    "SELECT count(*) FROM heats WHERE number = 0",
    [],
  )
  let empty = heats == 0 &&
    unscheduled == 0 &&
    self.db.count("SELECT count(*) FROM studios WHERE name <> 'Event Staff'", []) ==
    0
  let demo = self.auth is Some({ owner: "Demo", .. })
  page.showing(
    event_front(self, {
      name: event.name,
      location: @web.cut(event.location.unwrap_or(""), "\n").0
      .trim_end(chars="\r")
      .to_owned(),
      date: event.date.unwrap_or(""),
      heats,
      unscheduled,
      judges,
      djs,
      emcees,
      backnums: event.backnums,
      cloneable: empty && !demo && self.has_others(access.user),
      around: self.around(),
      campfire: if access.user is Some(_) && !demo {
        self.campfire
      } else {
        None
      },
    }),
  )
}
