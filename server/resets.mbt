// People who forgot their password: they're sent a link, and choose a new one with it. The front passes /password/ on to here, with
// its key, as it's the one that knows which address people came to: the link that's sent has that in it.

///|
/// How long a link works.
const LINK = 3_600_000L

///|
/// How long until someone is sent another, and how many they're sent in an hour.
const PAUSE = 60_000L

///|
const MOST_LINKS = 5L

///|
/// What nobody can guess: 32 letters. (`random` is for what's only to be different, and could be guessed.)
async fn secret() -> String {
  let file = @fs.open("/dev/urandom", mode=ReadOnly)
  defer file.close()
  @cloud.hex(file.read_exactly(16))
}

///|
/// What's kept of a link, so that whoever reads this disk can't use it.
fn kept_of(token : String) -> String {
  @cloud.hex(@cloud.sha256(@utf8.encode(token)))
}

///|
/// A place here to go back to, and never another site.
fn own_place(link : String?) -> String {
  match link {
    Some(link) if link.has_prefix("/") &&
      !link.has_prefix("//") &&
      link.iter().all(c => c > ' ' && c < '\u{7f}' && c != '\\') => link
    _ => "/studios/"
  }
}

///|
/// The address that people came to, which only the front knows.
fn came_to(request : @web.Request) -> String {
  "\{request.header("x-forwarded-proto").unwrap_or("https")}://\{request.header("x-forwarded-host").unwrap_or("")}"
}

///|
/// The user ids, and their addresses, that go with what someone says they are.
fn Decider::called(
  self : Decider,
  who : String,
) -> Array[(String, String)] raise {
  let index = open_database("\{self.volume}/index.sqlite3")
  defer index.sql.close()
  index
  .query(
    "SELECT userid, trim(email) FROM users WHERE ? <> '' AND (lower(userid) = lower(?1) OR lower(trim(email)) = lower(?1)) AND email <> '' ORDER BY id",
    [Text(who)],
  )
  .filter_map(row => {
    if row is [Text(name), Text(email)] {
      Some((name, email))
    } else {
      None
    }
  })
}

///|
/// Sends someone a link, unless they've just been sent one.
async fn Decider::send_link(
  self : Decider,
  userid : String,
  email : String,
  link : String,
  origin : String,
) -> Unit {
  guard self.mailer is Some(mailer) else {
    fail("there's no way to send email: see MAIL_DIR")
  }
  if !mailer.may(userid) {
    say(
      "someone asked for a new password, and isn't one that may be written to (MAIL_ONLY)",
    )
    return
  }
  let token = secret()
  let now = clock()
  self.db.exec("DELETE FROM resets WHERE at <= ?", [@db.int(now - LINK)])
  let before = self.db.query(
    "SELECT count(*), coalesce(max(at), 0) FROM resets WHERE userid = ?",
    [Text(userid)],
  )
  guard before is [[count, last], ..] &&
    count.int().unwrap_or(0) < MOST_LINKS &&
    now - last.int().unwrap_or(0) >= self.pause else {
    say("someone asked for a new password again, and already has a link")
    return
  }
  self.db.exec("INSERT INTO resets VALUES (?, ?, ?, ?)", [
    Text(kept_of(token)),
    Text(userid),
    Text(link),
    @db.int(now),
  ])
  // So they can ask again at once if it can't be sent.
  errdefer self.db.exec("DELETE FROM resets WHERE hash = ?", [
    Text(kept_of(token)),
  ])
  let address = "\{origin}/password/verify?token=\{token}"
  mailer.send(
    email,
    "Showcase password reset for \{userid}",
    "We received a request to reset the password for the Showcase account with the user id \{userid}. Nothing has been changed yet.\n\nChoose a new password here:\n\n\{address}\n\nThe link works once, for one hour. If you didn't ask for this, you needn't do anything: your password stays as it is.\n",
    @app.password_mailed(userid, address).text(),
  )
  say("a link to choose a new password was sent")
}

///|
/// Whose link it is, and where to go then, if it still works.
fn Decider::sent_to(self : Decider, token : String) -> (String, String)? raise {
  match
    self.db.query(
      "SELECT userid, link FROM resets WHERE hash = ?1 AND at > ?2 UNION ALL SELECT userid, link FROM invitations WHERE hash = ?1 AND at > ?3",
      [
        Text(kept_of(token)),
        @db.int(clock() - LINK),
        @db.int(clock() - INVITATION),
      ],
    ) {
    [[Text(userid), Text(link)], ..] if self.knows(userid) =>
      Some((userid, link))
    _ => None
  }
}

///|
/// /password/reset and /password/verify. What's slow or can fail is done after it's answered, in `background`, and the answer is the
/// same whoever it is: so nobody can find out who has an account.
fn Decider::password_pages(
  self : Decider,
  request : @web.Request,
  background : @async.TaskGroup[Unit],
) -> @web.Response raise {
  if request.is_forged() {
    return @web.Response::text("That came from another site.\n", status=403)
  }
  let given = name => request.params.get(name).unwrap_or("")
  match (request.meth, request.path) {
    ("GET", "/password/reset") =>
      @web.Response::html(
        @app.password_asked(own_place(request.params.get("link")), None),
      )
    ("POST", "/password/reset") => {
      let who = @web.strip(given("who"))
      let link = own_place(request.params.get("link"))
      if who == "" {
        return @web.Response::html(
          @app.password_asked(link, Some("Please say who you are.")),
          status=422,
        )
      }
      let origin = came_to(request)
      for user in self.called(who) {
        background.spawn_bg(no_wait=true, allow_failure=true, () => {
          self.send_link(user.0, user.1, link, origin) catch {
            e if @async.is_being_cancelled() => raise e
            e =>
              note("ERROR", "a link to choose a new password wasn't sent: \{e}")
          }
        })
      }
      @web.Response::html(
        @app.password_said(
          "Look at your email",
          "If there's an account by that user id or email address, we've sent it an email with a link. That can take a minute or two. If nothing comes, look among the junk, or ask whoever runs your event.",
          (link, "Back"),
        ),
      )
    }
    ("GET" | "POST", "/password/verify") => {
      let token = given("token")
      guard self.sent_to(token) is Some((userid, link)) else {
        return @web.Response::html(
          @app.password_said(
            "This link doesn't work any more",
            "A link works once: for one hour, or for a week if it's an invitation. You can ask for another.",
            ("/password/reset", "Ask for another"),
          ),
          status=410,
        )
      }
      // (Programs that check email open what's in it, so only a form changes anything.)
      if request.meth == "GET" {
        return @web.Response::html(@app.password_chosen(userid, token, None))
      }
      let word = given("password")
      let problem = if @web.is_blank(word) {
        Some("The password can't be blank.")
      } else if word.iter().any(c => c < ' ') {
        Some("That has something in it that can't be typed when signing in.")
      } else if word != given("again") {
        Some("Those two aren't the same.")
      } else {
        None
      }
      if problem is Some(_) {
        return @web.Response::html(
          @app.password_chosen(userid, token, problem),
          status=422,
        )
      }
      // Its links are gone with it: also one that someone else asked for.
      self.db.transaction(() => {
        for table in ["resets", "invitations"] {
          self.db.exec("DELETE FROM \{table} WHERE userid = ?", [Text(userid)])
        }
        self.set_password(userid, "\{userid}:\{@web.apr1(word, salt())}")
      })
      say("someone chose a new password")
      @web.Response::html(
        @app.password_said(
          "Your password is changed",
          "It counts from now on. Your browser will ask for it.",
          (link, "Continue"),
        ),
      )
    }
    _ => @web.Response::text("There's nothing here.\n", status=404)
  }
}

///|
/// What the front asks for, for someone: their own pages here, or one that it keeps (pages.mbt). Nothing else is passed on.
async fn Decider::for_front(
  self : Decider,
  request : @http.Request,
  body : Bytes,
  background : @async.TaskGroup[Unit],
) -> @web.Response {
  let headers : Map[String, String] = Map([])
  for name, value in request.headers {
    headers[name.to_string().to_lower()] = value
  }
  // A proxy between may add its own name after the front's.
  for name in ["x-forwarded-host", "x-forwarded-proto"] {
    if headers.get(name) is Some(value) {
      headers[name] = @web.strip(@web.cut(value, ",").0)
    }
  }
  let asked = @web.Request::new(
    method_name(request.meth),
    request.path,
    headers,
    body,
  ) catch {
    _ => return @web.Response::text("That can't be read.\n", status=400)
  }
  if asked.path.split("/").map(part => part.to_owned()).collect()
    is ["", "studios", key, "request" | "auth" as what] {
    let key = @web.unescape(key, plus=false)
    return own_page(
      if what == "auth" {
        self.access(asked, key, background)
      } else {
        self.new_event(asked, key)
      },
    )
  }
  if !asked.path.has_prefix("/password/") {
    if asked.meth != "GET" {
      return @web.Response::text("There's nothing here.\n", status=404)
    }
    return self.shared_page(asked)
  }
  own_page(self.password_pages(asked, background))
}

///|
/// A page that's for one person, and isn't to be kept, or shown inside another.
fn own_page(page : @web.Response) -> @web.Response {
  page
  .with_header("Cache-Control", "no-store")
  // The address of this page is a secret, and nothing from elsewhere is in it.
  .with_header("Referrer-Policy", "no-referrer")
  .with_header(
    "Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'",
  )
}
