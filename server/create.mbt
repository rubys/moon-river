// Making an event: a studio's owner asks for it on a page that the front passes on, and is taken to it. What was asked for is kept first
// (`created`). Then an empty database is put in the cloud, the index has the event (`publish`, decide.mbt), and it's decided
// which host has it. If this ends anywhere in between, it goes on from there when it starts again.

///|
/// An event that was asked for here.
priv struct Created {
  /// Its database's name: 2027-boston-spring-fling.
  name : String
  path : String
  year : Int64
  location : Int64
  key : String
  title : String
  date : String
  host : String
  /// Whether its database is in the cloud, and whether it's in the index there.
  made : Bool
  sent : Bool
}

///|
/// How long someone waits for it, before they're told to look later.
const MAKING = 12_000L

///|
fn Decider::created(
  self : Decider,
  which : String,
  args : Array[@db.Value],
) -> Array[Created] raise {
  self.db
  .query(
    "SELECT name, path, year, location, key, title, date, host, made, sent FROM created WHERE \{which} ORDER BY at",
    args,
  )
  .filter_map(row => {
    guard row
      is [
        Text(name),
        Text(path),
        Integer(year),
        Integer(location),
        Text(key),
        Text(title),
        Text(date),
        Text(host),
        made,
        sent,
      ] else {
      return None
    }
    Some({
      name,
      path,
      year,
      location,
      key,
      title,
      date,
      host,
      made: made is Integer(1),
      sent: sent is Integer(1),
    })
  })
}

///|
/// Puts an empty event in the cloud: what showcase starts one with, and the name and date that it was given.
async fn Decider::make(self : Decider, event : Created) -> Unit {
  let file = "\{self.volume}/publish/\{event.name}.sqlite3"
  @fs.mkdir("\{self.volume}/publish", recursive=true, allow_exist=true)
  @fs.write_file(
    file,
    @fs.read_file(DEMO).binary(),
    create_mode=CreateOrTruncate,
    permission=0o600,
  )
  defer (@fs.remove(file) catch { _ => () })
  let db = open_database(file)
  {
    defer db.sql.close()
    db.exec(
      "UPDATE events SET name = ?, date = ?, updated_at = strftime('%Y-%m-%d %H:%M:%f', 'now')",
      [Text(event.title), Text(event.date)],
    )
  }
  let response = @async.with_timeout(30_000, () => {
    put(
      signer(self.cloud)("PUT", "db/\{event.name}.sqlite3"),
      @fs.read_file(file).binary(),
      {},
    )
  })
  if response.code != 200 {
    fail("the cloud answered \{response.code}")
  }
  self.db.exec("UPDATE created SET made = 1 WHERE name = ?", [Text(event.name)])
}

///|
fn Created::list_in(self : Created, index : @db.Db) -> Unit raise {
  // (It is, if this ended before it was noted.)
  if index.count(
      "SELECT count(*) FROM showcases WHERE year = ? AND location_id = ? AND key = ?",
      [Integer(self.year), Integer(self.location), Text(self.key)],
    ) >
    0 {
    return
  }
  index.exec(
    "INSERT INTO showcases (year, key, name, location_id, date, host_id, \"order\", created_at, updated_at) SELECT ?, ?, ?, ?, ?, (SELECT id FROM hosts WHERE key = ? AND app = 'moon-river'), coalesce((SELECT max(\"order\") FROM showcases), 0) + 1, strftime('%Y-%m-%d %H:%M:%f', 'now'), strftime('%Y-%m-%d %H:%M:%f', 'now')",
    [
      Integer(self.year),
      Text(self.key),
      Text(self.title),
      Integer(self.location),
      Text(self.date),
      Text(self.host),
    ],
  )
}

///|
/// It's in the index, and from here on its host has it.
fn Decider::begin(self : Decider, event : Created) -> Unit raise {
  self.db.transaction(() => {
    if !self.said.contains(event.name) {
      self.version += 1
      self.keep(
        {
          ..@moving.start(event.name, event.host, "db/\{event.name}.sqlite3"),
          version: self.version,
        },
        "it was made",
      )
    }
    self.db.exec("UPDATE created SET sent = 1 WHERE name = ?", [
      Text(event.name),
    ])
  })
  self.paths[event.name] = event.path
  say(
    "decision \{self.version}, \{event.name}: it's new, and \{event.host} has it",
  )
}

///|
/// Whether the cloud has anything of an event by this name: a database, or a copy from a first turn on that host.
async fn Decider::has_of(self : Decider, name : String, host : String) -> Bool {
  let response = @async.with_timeout(20_000, () => {
    let (response, data) = @http.get(
      signer(self.cloud)("GET", "db/\{name}.sqlite3"),
      headers=strictly({ "Range": "bytes=0-0" }),
    )
    ignore(data.binary())
    response
  })
  match response.code {
    404 => newest(self.cloud, name, "1-\{host}", 0) > 0
    200 | 206 => true
    code => fail("the cloud answered \{code}")
  }
}

///|
/// Whose name and password these are.
fn Decider::signed_in(self : Decider, request : @web.Request) -> String? raise {
  guard request.header("authorization") is Some(given) &&
    @web.basic(given) is Some((name, password)) &&
    self.common.db.query("SELECT password FROM users WHERE userid = ?", [
      Text(name),
    ])
    is [[Text(line)]] &&
    @web.opens(line, name, password) else {
    return None
  }
  Some(name)
}

///|
/// /studios/KEY/request
async fn Decider::new_event(
  self : Decider,
  request : @web.Request,
  key : String,
) -> @web.Response {
  let index = self.common.db
  guard self.new_on is Some(host) &&
    @app.studio_by(index, key) is Some((_, studio)) else {
    return @web.Response::text("Not found", status=404)
  }
  if request.is_forged() {
    return @web.Response::text("That came from another site.\n", status=403)
  }
  guard self.signed_in(request) is Some(user) else {
    return @web.ask_to_sign_in()
  }
  let back = "/studios/\{@web.percent(key)}/"
  if !@app.runs_studio(index, user, studio) {
    return @web.Response::html(
      @app.password_said(
        "Only for the studio's owner",
        "You're signed in as \{user}. Only whoever owns \{studio} can make a new event for it.",
        (back, "Back to the studio"),
      ),
      status=403,
    )
  }
  let page = (problem : String?, status : Int32) => {
    @web.Response::html(
      @app.new_event_page(index, key, studio, request.params, problem),
      status~,
    )
  }
  if request.meth != "POST" {
    return page(None, 200)
  }
  let asked = () => @app.NewEvent::of(index, key, request.params, this_year())
  let name = try {
    // Someone who sends it twice is taken to the one that the first made.
    match self.just_made(key, request.params) {
      Some(name) => name
      None => {
        let event = asked()
        let path = event.path(index)
        let name = path.replace_all(old="/", new="-")
        let taken = "There's something by that name already. Please choose another, or ask for help."
        if self.said.contains(name) {
          raise @app.Unmade(taken)
        }
        if self.has_of(name, host) {
          note(
            "ERROR",
            "\{name} can't be made: it isn't in the index, and the cloud has something of it",
          )
          raise @app.Unmade(taken)
        }
        // Someone else may have asked for the same meanwhile. Nothing waits from here until it's kept.
        ignore(asked())
        if !self.created("name = ?", [Text(name)]).is_empty() {
          raise @app.Unmade(taken)
        }
        self.db.exec(
          "INSERT INTO created VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0)",
          [
            Text(name),
            Text(path),
            Integer(event.year),
            Integer(event.location),
            Text(event.key),
            Text(event.name),
            Text(event.date),
            Text(host),
            Text(user),
            @db.int(clock()),
          ],
        )
        self.ready.broadcast()
        name
      }
    }
  } catch {
    @app.Unmade(why) => return page(Some(why), 422)
    e => raise e
  }
  let end = @async.now() + MAKING
  for ;; {
    guard self.created("name = ?", [Text(name)]) is [event, ..] else {
      fail("\{name} was forgotten")
    }
    if event.sent {
      return @web.Response::redirect("/\{event.path}/", status=303)
    }
    let left = end - @async.now()
    if left <= 0 {
      return @web.Response::html(
        @app.password_said(
          "Your event is being made",
          "That takes longer than it should. It will be on your studio's page once it's there. You needn't ask again.",
          (back, "Back to the studio"),
        ),
        status=202,
      )
    }
    @async.with_timeout(left.to_int(), () => self.ready.wait()) catch {
      e if @async.is_being_cancelled() => raise e
      _ => ()
    }
  }
}

///|
/// The event that was made by the same form in the last two minutes.
fn Decider::just_made(
  self : Decider,
  key : String,
  params : @web.Params,
) -> String? raise {
  let given = name => @web.strip(params.get(name).unwrap_or(""))
  let (from, to) = (given("start_date"), given("end_date"))
  match
    self.db.query(
      "SELECT c.name FROM created c WHERE c.location = ? AND c.title = ? AND c.date IN (?, ?) AND c.at > ?",
      [
        match @app.studio_by(self.common.db, key) {
          Some((id, _)) => Integer(id)
          None => Null
        },
        Text(given("name")),
        Text(if to == "" || to == from { from } else { "\{from} - \{to}" }),
        Text("\{from} - \{to}"),
        @db.int(clock() - 120_000),
      ],
    ) {
    [[Text(name)], ..] => Some(name)
    _ => None
  }
}

///|
fn this_year() -> Int64 {
  @web.cast_int(@cloud.moment(clock() / 1000)[:4].to_owned()).unwrap_or(0)
}
