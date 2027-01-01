// Who may use a studio's events: its owner says, on a page that the front passes on. What's changed is kept first (`access`, and
// `invited` for someone who had no account), counts here at once, and goes into the index in the cloud (`publish`, decide.mbt).
// Hosts hear then that there's another index.

///|
/// How long an invitation works.
const INVITATION = 604_800_000L

///|
/// How many new people a studio may invite in a day.
const MOST_INVITED = 20L

///|
/// What was changed here of people, and isn't in the cloud's index yet.
priv struct Changed {
  /// New accounts: user ids, names, and lines for passwords.
  invited : Array[(String, String, String)]
  /// Who may, or no longer may, use a studio's events.
  access : Array[(String, String, Bool)]
  /// The number of the last of those.
  last : Int64
}

///|
fn Decider::changed(self : Decider) -> Changed raise {
  let access = []
  let mut last = 0L
  for
    row in self.db.query(
      "SELECT n, userid, studio, may FROM access WHERE sent = 0 ORDER BY n",
      [],
    ) {
    guard row is [Integer(n), Text(userid), Text(studio), may] else { continue }
    access.push((userid, studio, may is Integer(1)))
    last = n
  }
  {
    invited: self.db
    .query("SELECT userid, name, line FROM invited WHERE sent = 0", [])
    .filter_map(row => {
      if row is [Text(userid), Text(name), Text(line)] {
        Some((userid, name, line))
      } else {
        None
      }
    }),
    access,
    last,
  }
}

///|
fn Changed::is_empty(self : Changed) -> Bool {
  self.invited.is_empty() && self.access.is_empty()
}

///|
fn Changed::put_in(self : Changed, index : @db.Db) -> Unit raise {
  for user in self.invited {
    @app.add_user(index, user.0, user.1, user.2)
  }
  for change in self.access {
    @app.set_member(index, change.0, change.1, change.2)
  }
}

///|
/// These are in the cloud now. What was changed again meanwhile has another number.
fn Decider::sent(self : Decider, changed : Changed) -> Unit raise {
  self.db.transaction(() => {
    for user in changed.invited {
      self.db.exec("UPDATE invited SET sent = 1 WHERE userid = ?", [
        Text(user.0),
      ])
    }
    self.db.exec("UPDATE access SET sent = 1 WHERE n <= ?", [
      @db.int(changed.last),
    ])
  })
}

///|
/// Says that someone may use a studio's events, or may not. It's for the caller to have this in a transaction, and to tell of it.
fn Decider::set_access(
  self : Decider,
  userid : String,
  studio : String,
  may : Bool,
  by : String,
) -> Unit raise {
  self.db.exec(
    "INSERT OR REPLACE INTO access (userid, studio, may, by, at, sent) VALUES (?, ?, ?, ?, ?, 0)",
    [
      Text(userid),
      Text(studio),
      Integer(if may { 1 } else { 0 }),
      Text(by),
      @db.int(clock()),
    ],
  )
  @app.set_member(self.common.db, userid, studio, may)
}

///|
/// Why someone can't be added, for whoever asks.
priv suberror NotAdded {
  NotAdded(String)
}

///|
/// Adds someone by an email address or user id. Someone new is sent a link to choose a password, in `background`. Whether they're new.
async fn Decider::add_person(
  self : Decider,
  request : @web.Request,
  key : String,
  studio : String,
  by : String,
  background : @async.TaskGroup[Unit],
) -> Bool {
  let given = name => @web.strip(request.params.get(name).unwrap_or(""))
  let who = given("who")
  let name = given("name")
  if who == "" {
    raise NotAdded("Please say who: an email address, or a user id.")
  }
  let found = self.called(who)
  let found = match found.filter(user => user.0 == who) {
    // Their own user id, whoever else has that for an address.
    [user] => [user]
    _ => found
  }
  match found {
    [(userid, _)] => {
      self.db.transaction(() => self.set_access(userid, studio, true, by))
      self.ready.broadcast()
      say("someone was given access to a studio")
      return false
    }
    [] => ()
    several =>
      raise NotAdded(
        "More than one account has that address. Please give the user id of the one you mean: \{several.map(user => user.0).join(", ")}.",
      )
  }
  // (It's for signing in with as well, where small and large letters differ.)
  let email = who.to_lower()
  if !is_address(email) || email.length() > 100 {
    raise NotAdded(
      "There's no account by that user id. For someone new, give their email address.",
    )
  }
  if name.length() > 100 || name.iter().any(c => c < ' ') {
    raise NotAdded("That name is too long, or has something odd in it.")
  }
  guard self.mailer is Some(mailer) && mailer.may(email) else {
    raise NotAdded(
      "There's no account by that address, and this can't send an email there to invite them.",
    )
  }
  if self.db.count("SELECT count(*) FROM invited WHERE studio = ? AND at > ?", [
      Text(studio),
      @db.int(clock() - 86_400_000),
    ]) >=
    MOST_INVITED {
    raise NotAdded(
      "That's many new people for one day. Please add the others tomorrow, or ask for help.",
    )
  }
  let token = secret()
  let line = "\{email}:\{@web.apr1(secret(), salt())}"
  // Nothing waits from here until it's kept. Someone else may have invited them while this did.
  if !self.called(email).is_empty() {
    raise NotAdded("They've just been added. Please try again.")
  }
  self.db.transaction(() => {
    self.db.exec(
      "INSERT OR REPLACE INTO invited VALUES (?, ?, ?, ?, ?, ?, 0)",
      [
        Text(email),
        Text(name),
        Text(line),
        Text(studio),
        Text(by),
        @db.int(clock()),
      ],
    )
    self.db.exec("DELETE FROM invitations WHERE userid = ? OR at <= ?", [
      Text(email),
      @db.int(clock() - INVITATION),
    ])
    self.db.exec("INSERT INTO invitations VALUES (?, ?, ?, ?)", [
      Text(kept_of(token)),
      Text(email),
      Text("/studios/\{@web.percent(key)}/"),
      @db.int(clock()),
    ])
    @app.add_user(self.common.db, email, name, line)
    self.set_access(email, studio, true, by)
  })
  self.ready.broadcast()
  say("someone new was given access to a studio")
  let address = "\{came_to(request)}/password/verify?token=\{token}"
  background.spawn_bg(no_wait=true, allow_failure=true, () => {
    mailer.send(
      email,
      "Your access to \{studio}'s events",
      "\{studio} has given you access to its events in Showcase. Your user id is \{email}.\n\nChoose a password here:\n\n\{address}\n\nThe link works once, for a week. If you don't know what this is about, you needn't do anything.\n",
      @app.invitation_mailed(studio, email, address).text(),
    ) catch {
      e if @async.is_being_cancelled() => raise e
      e => note("ERROR", "an invitation wasn't sent: \{e}")
    }
  })
  true
}

///|
/// /studios/KEY/auth
async fn Decider::access(
  self : Decider,
  request : @web.Request,
  key : String,
  background : @async.TaskGroup[Unit],
) -> @web.Response {
  let index = self.common.db
  guard @app.studio_by(index, key) is Some((location, studio)) else {
    return @web.Response::text("Not found", status=404)
  }
  if request.is_forged() {
    return @web.Response::text("That came from another site.\n", status=403)
  }
  guard self.signed_in(request) is Some(user) else {
    return @web.ask_to_sign_in()
  }
  let here = "/studios/\{@web.percent(key)}"
  if !@app.runs_studio(index, user, studio) {
    return @web.Response::html(
      @app.password_said(
        "Only for the studio's owner",
        "You're signed in as \{user}. Only whoever owns \{studio} can say who has access to its events.",
        ("\{here}/", "Back to the studio"),
      ),
      status=403,
    )
  }
  let page = (notice : String?, problem : String?, status : Int32) => {
    let invited = self.db
      .query("SELECT userid FROM invitations", [])
      .filter_map(row => row[0].text())
    @web.Response::html(
      @app.studio_access_page(
        index,
        key,
        location,
        studio,
        invited,
        request.params,
        notice,
        problem,
      ),
      status~,
    )
  }
  let then = (did : String) => {
    @web.Response::redirect("\{here}/auth?did=\{did}", status=303)
  }
  match (request.meth, request.params.get("do")) {
    ("POST", Some("add")) => {
      let new = self.add_person(request, key, studio, user, background) catch {
        NotAdded(why) => return page(None, Some(why), 422)
        e => raise e
      }
      then(if new { "invited" } else { "added" })
    }
    ("POST", Some("save")) => {
      // Only of those who are on the page: nobody is added by this.
      let changes = @app.members(index, location, studio).filter(member => {
        request.params.get("may[\{member.userid}]") is Some(may) &&
        (may == "1") != member.may
      })
      self.db.transaction(() => {
        for member in changes {
          self.set_access(member.userid, studio, !member.may, user)
        }
      })
      if !changes.is_empty() {
        self.ready.broadcast()
        say("who has access to a studio was changed, for \{changes.length()}")
      }
      then("saved")
    }
    ("GET", _) =>
      page(
        match request.params.get("did") {
          Some("saved") => Some("Saved. It counts within a few seconds.")
          Some("added") =>
            Some("Added. They can sign in as they do elsewhere here.")
          Some("invited") =>
            Some(
              "Added, and we're sending them an email to choose a password. It can take a minute or two, or be among their junk.",
            )
          _ => None
        },
        None,
        200,
      )
    _ => @web.Response::text("There's nothing here.\n", status=404)
  }
}
