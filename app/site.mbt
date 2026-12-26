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
  read_only : Bool
  auth : Auth?
}

///|
/// Where on Fly.io this runs, which its pages use to come back to the same place.
pub(all) enum Region {
  Region(String)
  Machine(String)
}

///|
/// Who may see what in this event, read from the index database.
pub(all) struct Auth {
  /// RAILS_APP_OWNER: the studio putting on the event.
  owner : String
  index : @db.Db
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
  "<turbo-stream action=\"\{self.action}\" target=\"\{self.target}\">\n  <template>\n    \{self.content.text()}\n  </template>\n</turbo-stream>\n"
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
/// The event's settings that pages use.
pub(all) struct Event {
  ballrooms : Int64
  locked : Bool
  font_size : String?
  heat_cost : @db.Money?
  solo_cost : @db.Money?
  multi_cost : @db.Money?
}

///|
pub fn Site::event(self : Site) -> Event raise {
  match
    self.db.query(
      "SELECT ballrooms, locked, font_size, heat_cost, solo_cost, multi_cost FROM events LIMIT 1",
      [],
    ) {
    [[ballrooms, locked, font_size, heat, solo, multi], ..] =>
      {
        ballrooms: ballrooms.int().unwrap_or(1),
        locked: locked.bool(),
        font_size: font_size.text(),
        heat_cost: heat.money(),
        solo_cost: solo.money(),
        multi_cost: multi.money(),
      }
    _ => raise NotFound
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
  event : Event,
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
