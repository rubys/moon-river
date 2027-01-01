// A studio's owner says who may use its events. The admin's machine has this page, as it has the index (server/access.mbt).

///|
/// Someone on that page.
pub(all) struct Helper {
  userid : String
  name : String
  /// Whether they may use the studio's events.
  may : Bool
  /// Whether they own it. They can always change who may.
  owner : Bool
}

///|
/// Everyone who may use a studio's events, and its owner. Those who may use every event aren't said, as nobody else decides that.
pub fn members(
  index : @db.Db,
  location : Int64,
  studio : String,
) -> Array[Helper] raise {
  let members = []
  for
    row in index.query(
      "SELECT u.userid, coalesce(u.name1, ''), coalesce(u.sites, ''), l.id IS NOT NULL FROM users u LEFT JOIN locations l ON l.user_id = u.id AND l.id = ? WHERE u.userid <> '' ORDER BY lower(u.userid), u.userid",
      [Integer(location)],
    ) {
    guard row is [Text(userid), Text(name), Text(sites), owner] else {
      continue
    }
    let may = sites.split(",").any(site => site == studio)
    let owner = owner is Integer(1)
    if may || owner {
      members.push({ userid, name, may, owner, })
    }
  }
  members
}

///|
/// Has someone listed for a studio, or not. What else they're listed for stays.
pub fn set_member(
  index : @db.Db,
  userid : String,
  studio : String,
  may : Bool,
) -> Unit raise {
  guard index.query("SELECT coalesce(sites, '') FROM users WHERE userid = ?", [
      Text(userid),
    ])
    is [[Text(sites)], ..] else {
    return
  }
  let listed = sites
    .split(",")
    .map(site => site.to_owned())
    .filter(site => site != "")
    .collect()
  if listed.contains(studio) == may {
    return
  }
  let now = if may {
    [..listed, studio]
  } else {
    listed.filter(site => site != studio)
  }
  index.exec(
    "UPDATE users SET sites = ?, updated_at = strftime('%Y-%m-%d %H:%M:%f', 'now') WHERE userid = ?",
    [Text(now.join(",")), Text(userid)],
  )
}

///|
/// An account for someone new. `line` is for a password that nobody knows, until they choose one.
pub fn add_user(
  index : @db.Db,
  userid : String,
  name : String,
  line : String,
) -> Unit raise {
  index.exec(
    "INSERT INTO users (userid, email, name1, password, sites, created_at, updated_at) SELECT ?1, ?1, ?2, ?3, '', strftime('%Y-%m-%d %H:%M:%f', 'now'), strftime('%Y-%m-%d %H:%M:%f', 'now') WHERE NOT EXISTS (SELECT 1 FROM users WHERE userid = ?1)",
    [Text(userid), Text(name), Text(line)],
  )
}

///|
/// The page. `invited`: who hasn't chosen a password yet.
pub fn studio_access_page(
  index : @db.Db,
  key : String,
  location : Int64,
  studio : String,
  invited : Array[String],
  params : @web.Params,
  notice : String?,
  problem : String?,
) -> @web.Html raise {
  let given = name => params.get(name).unwrap_or("")
  plain_page(
    "Who has access",
    studio_access(
      studio,
      key,
      members(index, location, studio),
      invited,
      given("who"),
      given("name"),
      notice,
      problem,
    ),
  )
}

///|
pub fn invitation_mailed(
  studio : String,
  userid : String,
  address : String,
) -> @web.Html {
  invitation_mail(studio, userid, address)
}
