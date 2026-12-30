///|
/// Who's asking.
pub(all) struct Access {
  /// The user whose password was checked, if one was.
  user : String?
  /// Whether they're on this machine, which may see everything once signed in.
  here : Bool
}

///|
/// Who may use a route.
priv enum Rule {
  Anyone
  /// People listed for this event.
  Staff
  /// Those, and studio owners the event trusts this far: with studios, the owner of any of them.
  Owners(Array[Int64]?, trust~ : Int64)
}

///|
/// Everything is for staff unless it's listed here.
fn Site::rule(self : Site, meth : String, parts : Array[String]) -> Rule raise {
  // For what's about one person, their studio's owner.
  let of = (id, trust) => {
    let person : @rows.Person = find(self.db, id_of(id))
    Owners(person.studio_id.map(id => [id]), trust~)
  }
  // What's printed is for those who may see the page.
  let parts = match parts {
    [.. before, last] if last.strip_suffix(".typst") is Some(page) =>
      [..before.to_owned(), page.to_owned()]
    _ => parts
  }
  match (meth, parts) {
    // The event's front page.
    ("GET", [""]) => Owners(None, trust=25)
    (
      "GET",
      ["up"]
      | ["public" | "event", "counter"]
      | ["public", "counter-art", _]
      | ["public", "tables" | "heats"]
      // For those who have the link.
      | ["public", "recordings", "student", _]
      | ["public", "recordings", "student", _, _]
      // Only code: a browser may fetch its worker without the password it has.
      | ["offline", _],
    ) => Anyone
    ("GET", ["studios"]) => Owners(None, trust=25)
    ("GET", ["studios", "new" | "invoices" | "labels.csv"]) => Staff
    (
      "GET",
      ["studios", id]
      | ["studios", id, "solos" | "invoice" | "student-invoices" | "scores"],
    ) => Owners(Some([id_of(id)]), trust=25)
    ("GET", ["people", "new"]) | ("POST", ["people"] | ["people", "type"]) =>
      Owners(None, trust=50)
    // The other lists.
    (
      "GET",
      [
        "people",
        "students"
        | "guests"
        | "professionals"
        | "staff"
        | "couples"
        | "backs"
        | "back-numbers"
        | "labels"
        | "heats"
        | "scores"
        | "guest-passes"
        | "certificates"
        | "get_questions",
      ],
    ) => Staff
    ("GET", ["people", id] | ["people", id, "scores"]) => of(id, 25L)
    ("GET", ["people", id, "edit" | "invoice" | "instructor_invoice"])
    | ("PATCH" | "PUT" | "DELETE", ["people", id]) => of(id, 50L)
    ("GET", ["entries", "new"]) | ("POST", ["entries"]) =>
      Owners(None, trust=50)
    ("GET", ["entries", id, "edit"])
    | ("PATCH" | "PUT" | "DELETE", ["entries", id]) => {
      let entry : @rows.Entry = find(self.db, id_of(id))
      Owners(self.entry_studio(entry).map(id => [id]), trust=50)
    }
    ("GET", ["heats", id, "edit"])
    | ("PATCH" | "PUT" | "DELETE", ["heats", id]) => {
      let heat : @rows.Heat = find(self.db, id_of(id))
      Owners(
        self.entry_studio(find(self.db, heat.entry_id)).map(id => [id]),
        trust=50,
      )
    }
    ("GET", ["solos", "new"]) | ("POST", ["solos"]) => Owners(None, trust=50)
    ("GET", ["formations", "new"]) => Owners(None, trust=50)
    ("GET", ["formations", id, "edit"]) => {
      let solo : @rows.Solo = find(self.db, id_of(id))
      let heat : @rows.Heat = find(self.db, solo.heat_id)
      let studio = self.entry_studio(find(self.db, heat.entry_id))
      Owners(studio.map(id => [id]), trust=50)
    }
    ("GET", ["solos", "djlist"]) => Staff
    ("GET", ["solos", _]) => Owners(None, trust=25)
    // Anyone in it may be from another studio.
    ("GET", ["solos", id, "edit" | "song"])
    | ("PATCH" | "PUT", ["solos", id]) =>
      Owners(Some(self.solo_studios(id_of(id))), trust=25)
    ("DELETE", ["solos", id]) =>
      Owners(Some(self.solo_studios(id_of(id))), trust=50)
    ("POST", ["categories", "toggle_lock"] | ["categories", _, "toggle_lock"]) =>
      Owners(None, trust=100)
    _ => Staff
  }
}

///|
/// Whether a path can be seen without signing in, so the server knows not to ask.
pub fn Site::is_public(self : Site, path : String) -> Bool {
  self.is_index() || is_public(self.root, path)
}

///|
/// The same, for an event that's served under `root`.
pub fn is_public(root : String, path : String) -> Bool {
  match path.strip_prefix(root) {
    Some(
      "/up"
      | "/public/counter"
      | "/event/counter"
      | "/public/tables"
      | "/public/heats",
    ) => true
    Some(rest) =>
      rest.has_prefix("/public/counter-art/") ||
      rest.has_prefix("/public/recordings/student/") ||
      (
        rest.strip_prefix("/offline/") is Some(file) &&
        offline_files.contains(file.to_owned())
      )
    None => false
  }
}

///|
/// Not allowed. `ask`: offer to sign in as someone else.
priv suberror Forbidden {
  Forbidden(ask~ : Bool)
}

///|
fn sites(index : @db.Db, user : String) -> String? raise {
  match index.value("SELECT sites FROM users WHERE userid = ?", [Text(user)]) {
    Text(sites) => Some(sites)
    _ => None
  }
}

///|
fn owned(index : @db.Db, user : String) -> Array[String] raise {
  let owned = []
  for
    r in index.query(
      "SELECT name, sisters FROM users INNER JOIN locations ON locations.user_id = users.id WHERE users.userid = ?",
      [Text(user)],
    ) {
    for names in r {
      if names is Text(names) {
        owned.append(names.split(",").map(s => s.to_owned()).to_array())
      }
    }
  }
  owned
}

///|
fn trust(index : @db.Db, owner : String) -> Int64 raise {
  index.count("SELECT trust_level FROM locations WHERE name = ?", [Text(owner)])
}

///|
/// Everything an event of `owner`'s needs to know of a user, for one that can't ask the index itself.
pub fn Asker::of(index : @db.Db, user : String, owner : String) -> Asker raise {
  {
    sites: sites(index, user),
    owned: owned(index, user),
    trust: trust(index, owner),
  }
}

///|
/// Whether the user is listed for this event, or for all of them.
fn Auth::lists(self : Auth, user : String) -> Bool raise {
  let sites = match self.known {
    Index(index) => sites(index, user)
    Told(asker) => asker.sites
  }
  sites is Some(sites) &&
  sites.split(",").any(s => s == self.owner || s == "index")
}

///|
/// The studios the user owns, with their sister studios.
fn Auth::owned(self : Auth, user : String) -> Array[String] raise {
  match self.known {
    Index(index) => owned(index, user)
    Told(asker) => asker.owned
  }
}

///|
/// How far the event trusts studio owners.
fn Auth::trust(self : Auth) -> Int64 raise {
  match self.known {
    Index(index) => trust(index, self.owner)
    Told(asker) => asker.trust
  }
}

///|
/// Raises unless `access` may use the route.
fn Site::allow(self : Site, rule : Rule, access : Access) -> Unit raise {
  if rule is Anyone {
    return
  }
  guard self.auth is Some(auth) else { return }
  if auth.owner == "Demo" {
    return
  }
  guard access.user is Some(user) else { raise Forbidden(ask=true) }
  if access.here || auth.lists(user) {
    return
  }
  let trust = auth.trust()
  // A studio's own owner; without a studio, the owner of any that's here.
  let site_owner = (studios : Array[Int64]?) => {
    let owned = auth.owned(user)
    owned.contains("index") ||
    (match studios {
      Some(ids) => {
        let names = ids.map(id => {
          let studio : @rows.Studio = find(self.db, id)
          studio.name
        })
        names.iter().any(name => owned.contains(name))
      }
      None =>
        self.db
        .query("SELECT name FROM studios", [])
        .iter()
        .any(r => r is [Text(name), ..] && owned.contains(name))
    })
  }
  match rule {
    Owners(studios, trust=needed) if trust >= needed =>
      if !site_owner(studios) {
        raise Forbidden(ask=false)
      }
    Owners(_, ..) => {
      let owned = auth.owned(user)
      if !owned.contains("index") && !owned.contains(auth.owner) {
        raise Forbidden(ask=true)
      }
    }
    _ => if trust < 75 || !site_owner(None) { raise Forbidden(ask=false) }
  }
}
