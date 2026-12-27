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
  /// Those, and studio owners the event trusts: with a studio, its own owner.
  Owners(Int64?)
}

///|
/// Everything is for staff unless it's listed here.
fn rule(meth : String, parts : Array[String]) -> Rule raise {
  match (meth, parts) {
    (
      "GET",
      ["up"]
      | ["public" | "event", "counter"]
      | ["public", "counter-art", _]
      // Only code: a browser may fetch its worker without the password it has.
      | ["offline", _],
    ) => Anyone
    ("GET", ["studios"]) => Owners(None)
    ("GET", ["studios", "new"]) => Staff
    ("GET", ["studios", id]) => Owners(Some(id_of(id)))
    _ => Staff
  }
}

///|
/// Whether a path can be seen without signing in, so the server knows not to ask.
pub fn Site::is_public(self : Site, path : String) -> Bool {
  match path.strip_prefix(self.root) {
    Some("/up" | "/public/counter" | "/event/counter") => true
    Some(rest) =>
      rest.has_prefix("/public/counter-art/") ||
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
/// Whether the user is listed for this event, or for all of them.
fn Auth::lists(self : Auth, user : String) -> Bool raise {
  match
    self.index.value("SELECT sites FROM users WHERE userid = ?", [Text(user)]) {
    Text(sites) => sites.split(",").any(s => s == self.owner || s == "index")
    _ => false
  }
}

///|
/// The studios the user owns, with their sister studios.
fn Auth::owned(self : Auth, user : String) -> Array[String] raise {
  let owned = []
  for
    r in self.index.query(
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
/// How far the event trusts studio owners.
fn Auth::trust(self : Auth) -> Int64 raise {
  self.index.count("SELECT trust_level FROM locations WHERE name = ?", [
    Text(self.owner),
  ])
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
  let site_owner = studio => {
    let owned = auth.owned(user)
    owned.contains("index") ||
    (match studio {
      Some(id) => {
        let studio : @rows.Studio = find(self.db, id)
        owned.contains(studio.name)
      }
      None =>
        self.db
        .query("SELECT name FROM studios", [])
        .iter()
        .any(r => r is [Text(name), ..] && owned.contains(name))
    })
  }
  match rule {
    Owners(studio) if trust >= 25 =>
      if !site_owner(studio) {
        raise Forbidden(ask=false)
      }
    Owners(_) => {
      let owned = auth.owned(user)
      if !owned.contains("index") && !owned.contains(auth.owner) {
        raise Forbidden(ask=true)
      }
    }
    _ => if trust < 75 || !site_owner(None) { raise Forbidden(ask=false) }
  }
}
