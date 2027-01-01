///|
/// Everything a request needs besides itself: one event, and where it's served.
pub(all) struct Site {
  db : @db.Db
  /// The event's name, such as 2025-boston: RAILS_APP_DB.
  name : String
  /// What its paths start with, such as /showcase/2025/boston, or "".
  root : String
  /// Where shared files such as the favicon are: RAILS_RELATIVE_URL_ROOT, or "".
  assets : String
  locale : String
  logo : String
  /// The page's <head>, captured from showcase's build.
  head : String
  papersize : String?
  /// RAILS_CABLE_PATH, if live updates are somewhere other than under `root`.
  cable : String?
  region : Region?
  /// RAILS_PROXY_HOST: which of showcase's hosts this is, if it says.
  host : String?
  read_only : Bool
  /// Where uploaded files are kept: RAILS_STORAGE.
  storage : String?
  /// Signs an address for a file in the cloud: GET or PUT, and its key. None if there's no key to the
  /// cloud here.
  cloud : ((String, String) -> String)?
  /// Signs a text, so that it's known here for its own. None if there's nothing to sign with.
  seal : ((String) -> String)?
  /// A random order for so many couples: each one's place, once.
  deal : (Int32) -> Array[Int32]
  /// A name for an uploaded file that no other has.
  new_key : () -> String
  auth : Auth?
  /// All the events, if this knows of them.
  index : @db.Db?
  /// The event that this one's to be started from, for the request that does it.
  other : @db.Db?
  /// The maps for the index's pages, by name: what's inside each <svg>.
  maps : Map[String, String]
  /// Where the demo is. None if there's none here, and then it's showcase's.
  demo : String?
  /// CAMPFIRE_INVITE_URL: where those who run events can ask.
  campfire : String?
  /// Whether the page of a studio's events leads to the one that makes another.
  creates : Bool
  /// When this program started, which tells its copies of the event from an earlier one's.
  started : String
  /// Says that something went wrong which whoever asked is only told in part.
  report : (String) -> Unit
  /// Whether this is a judge's own browser.
  offline : Bool
}

///|
/// Where on Fly.io this runs, which its pages use to come back to the same place.
pub(all) enum Region {
  Region(String)
  Machine(String)
}

///|
/// Who may see what in this event.
pub(all) struct Auth {
  /// RAILS_APP_OWNER: the studio putting on the event.
  owner : String
  known : Known
}

///|
/// Where what's known of whoever is asking comes from.
pub(all) enum Known {
  Index(@db.Db)
  /// The index is somewhere else, and this is what it said of the one who's asking.
  Told(Asker)
}

///|
/// What an event needs to know of someone.
pub(all) struct Asker {
  /// What they're listed for: studios, or "index" for all of them.
  sites : String?
  /// The studios they own, with their sister studios.
  owned : Array[String]
  /// How far the event's own studio trusts studio owners.
  trust : Int64
}

///|
/// A live update for open pages.
pub(all) struct Broadcast {
  stream : String
  action : String
  target : String
  content : @web.Html
}

///|
pub fn Broadcast::markup(self : Broadcast) -> String {
  if self.action == "remove" {
    return "<turbo-stream action=\"remove\" target=\"\{self.target}\"></turbo-stream>\n"
  }
  "<turbo-stream action=\"\{self.action}\" target=\"\{self.target}\">\n  <template>\n    \{self.content.text()}\n  </template>\n</turbo-stream>\n"
}

///|
/// The update as the answer to a page that asked for it.
fn Broadcast::response(self : Broadcast) -> @web.Response {
  {
    ..@web.Response::text(self.markup()),
    headers: [("Content-Type", "text/vnd.turbo-stream.html; charset=utf-8")],
  }
}

///|
/// An answer, and the live updates to send now that its changes are saved.
pub(all) struct Answer {
  response : @web.Response
  broadcasts : Array[Broadcast]
}

///|
/// No such record or page (404).
pub(all) suberror NotFound {
  NotFound
}

///|
/// What was asked can't be saved (422).
pub(all) suberror Invalid {
  Invalid(String)
}

///|
/// The event itself: `events` has one row.
fn Site::event(self : Site) -> @rows.Event raise {
  match @rows.first(self.db, "", []) {
    Some(event) => event
    None => raise NotFound
  }
}

///|
/// Rails' `num_ballrooms`: how many rooms an event's ballroom setting means.
fn rooms(setting : Int64) -> Int64 {
  match setting {
    1 => 1
    2 | 3 | 4 => 2
    5 => 3
    6 => 4
    _ => 2
  }
}

///|
/// The ballrooms a studio can prefer.
fn Site::ballroom_options(
  self : Site,
  event : @rows.Event,
) -> Array[(String, String)] raise {
  let most = self.db.count("SELECT max(ballrooms) FROM categories", [])
  let mut count = if rooms(event.ballrooms) > most {
    rooms(event.ballrooms)
  } else {
    most
  }
  if count > 4 {
    count = rooms(count)
  }
  Array::makei(count.to_int(), i => {
    let letter = ('A'.to_int() + i).unsafe_to_char().to_string()
    (letter, letter)
  })
}
