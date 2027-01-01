///|
fn env(name : String) -> String? {
  match @env.get_env_var(name) {
    Some("") => None
    v => v
  }
}

///|
/// Which place each of so many gets, at random.
fn shuffled(n : Int32) -> Array[Int32] {
  let order = Array::makei(n, i => i)
  order.shuffle(rand=limit => random.int(limit~))
}

///|
let random : @random.Rand = @random.Rand::chacha8(
  seed=@utf8.encode("\{@env.now()}moon-river-ranks-0123456789abcdef"[:32]),
)

///|
/// A file's name in storage, as Active Storage makes them.
fn new_key() -> String {
  let letters = "0123456789abcdefghijklmnopqrstuvwxyz".to_array()
  String::from_array(Array::makei(28, _ => letters[random.int(limit=36)]))
}

///|
/// The one event to serve, from the environment Navigator gives Rails.
async fn one_event(login~ : Bool, volume : String) -> @app.Site {
  let name = match env("RAILS_APP_DB") {
    Some(name) => name
    None =>
      fail("RAILS_APP_DB isn't set: the event to serve, such as 2025-boston")
  }
  let file = "\{volume}/\{name}.sqlite3"
  // SQLite would make an empty one.
  if !@fs.exists(file) {
    fail("no database \{file}")
  }
  let auth : @app.Auth? = if !login {
    None
  } else {
    match env("RAILS_APP_OWNER") {
      Some(owner) =>
        Some({ owner, known: Index(open_database("\{volume}/index.sqlite3")), })
      None =>
        fail(
          "RAILS_APP_OWNER isn't set: who the event belongs to (or use --no-login)",
        )
    }
  }
  let db = open_database(file)
  let index = match auth {
    Some({ known: Index(index), .. }) => Some(index)
    _ if @fs.exists("\{volume}/index.sqlite3") =>
      Some(open_database("\{volume}/index.sqlite3"))
    _ => None
  }
  { ..site(name, db, auth), index, }
}

///|
/// All the events there are, from the folder or the cloud that EVENTS_FROM says. See events.mbt.
async fn many_events(login~ : Bool, from : String, volume : String) -> Events {
  let source = if from == "cloud" {
    guard cloud() is Some(cloud) else {
      fail(
        "EVENTS_FROM is cloud, but there's no key to it: see AWS_ACCESS_KEY_ID",
      )
    }
    Cloud(signer(cloud))
  } else {
    Folder(from)
  }
  source.fetch_index(volume) catch {
    Missing(_) if source is Cloud(_) =>
      fail(
        "there's no db/index.sqlite3 in the bucket that BUCKET_NAME says, \{env("BUCKET_NAME").unwrap_or("")}, or no such bucket",
      )
    Missing(_) => fail("there's no index.sqlite3 in EVENTS_FROM, \{from}")
    e => raise e
  }
  let index = open_database("\{volume}/index.sqlite3")
  let auth : @app.Auth? = if login {
    Some({ owner: "", known: Index(index), })
  } else {
    None
  }
  let common = common_site(index, auth)
  let home = Home::new(index, from, volume)
  // Where they're copies, they go when the machine does.
  let trial = if from == volume {
    "This is a trial. What you change here is only kept until the events are next refreshed."
  } else {
    "This is a trial. What you change here is lost when it restarts, and never reaches the real event."
  }
  Events::new(
    {
      ..common,
      // One for all would do for Navigator, which goes by the stream. Here the address says which event.
      cable: if env("TURBO_CABLE_BROADCAST_URL") is Some(_) {
        common.cable
      } else {
        None
      },
      head: "\{common.head}\n<style>body::after { content: '\{trial}'; position: fixed; bottom: 0; left: 50%; transform: translateX(-50%); padding: 0 1em; background: #b91c1c; color: white; font-size: 14px; pointer-events: none; z-index: 1000 }</style>",
    },
    source,
    index,
    volume,
    home~,
    head=common.head,
  )
}

///|
/// What bin/assets took from showcase. Without them there are only the dots.
async fn maps() -> Map[String, String] {
  let maps : Map[String, String] = Map([])
  for name in ["us", "eu", "au", "jp"] {
    let file = "public/maps/\{name}.svg"
    if @fs.exists(file) {
      maps[name] = @fs.read_file(file).text()
    }
  }
  maps
}

///|
/// An event's site, or what all have in common: from the environment.
async fn site(name : String, db : @db.Db, auth : @app.Auth?) -> @app.Site {
  let assets = env("RAILS_RELATIVE_URL_ROOT").unwrap_or("")
  let root = match env("RAILS_APP_SCOPE") {
    Some(scope) => "\{assets}/\{scope}"
    None => assets
  }
  let head = if env("SHOWCASE_HEAD").unwrap_or("head.html") is file &&
    @fs.exists(file) {
    @fs.read_file(file).text()
  } else {
    "<title>Showcase</title>"
  }
  let region : @app.Region? = match
    (env("FLY_REGION"), env("FLY_APP_NAME"), env("FLY_MACHINE_ID")) {
    (Some(r), Some("smooth"), _) => Some(Region(r))
    (Some(_), _, Some(m)) => Some(Machine(m))
    _ => None
  }
  {
    db,
    name,
    root,
    assets,
    locale: env("RAILS_LOCALE").unwrap_or("en_US"),
    logo: env("SHOWCASE_LOGO").unwrap_or("intertwingly.png"),
    head,
    papersize: env("PAPERSIZE"),
    cable: env("RAILS_CABLE_PATH"),
    region,
    deal: if @env.args().contains("--deal-in-order") {
      // Every other one, and then the rest, as bin/rails-run has Rails do it.
      n => {
        let half = (n + 1) / 2
        Array::makei(n, i => if i < half { i * 2 } else { (i - half) * 2 + 1 })
      }
    } else {
      shuffled
    },
    read_only: env("SHOWCASE_READONLY") is Some(_),
    storage: env("RAILS_STORAGE"),
    cloud: cloud().map(signer),
    seal: sealer(),
    host: env("RAILS_PROXY_HOST"),
    new_key,
    auth,
    started: @env.now().to_string(),
    report: why => note("ERROR", why),
    offline: false,
    index: None,
    other: None,
    maps: {},
    demo: None,
    campfire: env("CAMPFIRE_INVITE_URL"),
    creates: false,
  }
}

///|
/// What crawlers are told, for as long as this is a trial: to stay away. bin/build-object says the same.
const ROBOTS = "User-agent: *\nDisallow: /\n"

///|
/// A file of the page's own, such as a stylesheet. Navigator serves these in production.
fn static_file(assets : String, path : String) -> (String, String)? {
  // The logo and, unless it was built with a prefix, the head's assets are at the top.
  let rest = path.strip_prefix(assets).map(s => s.to_owned()).unwrap_or(path)
  // The browser's half is the app's to answer: it's for those signed in, and has headers of its own.
  guard rest.has_prefix("/") &&
    !rest.has_prefix("/offline/") &&
    !rest.contains("..") &&
    rest
    .iter()
    .all(c => {
      c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '/' | '.' | '-' | '_' | '@')
    }) else {
    return None
  }
  let kind = if rest.has_suffix(".js") || rest.has_suffix(".mjs") {
    "text/javascript"
  } else if rest.has_suffix(".css") {
    "text/css"
  } else if rest.has_suffix(".png") {
    "image/png"
  } else if rest.has_suffix(".gif") {
    "image/gif"
  } else if rest.has_suffix(".jpg") {
    "image/jpeg"
  } else if rest.has_suffix(".webp") {
    "image/webp"
  } else if rest.has_suffix(".svg") {
    "image/svg+xml"
  } else if rest.has_suffix(".wasm") {
    "application/wasm"
  } else {
    return None
  }
  Some(("public\{rest}", kind))
}

///|
/// A page of the documentation, if that's what is asked for and bin/assets has made it.
async fn documentation(site : @app.Site, path : String) -> @web.Response? {
  if site.docs_bare(path) {
    return Some(site.docs_start())
  }
  guard site.docs_page(path) is Some(name) else { return None }
  let file = "public/docs/\{name}.html"
  if !@fs.exists(file) {
    return Some(@web.Response::text("Not found", status=404))
  }
  let head = @fs.read_file("public/docs-head.html").text()
  Some(site.docs_answer(name, head, @fs.read_file(file).text()))
}

///|
/// The most a request may send: about 40 songs at once. It takes three times that in memory.
const MOST = 150_000_000

///|
/// The request's body, or None if it's more than that. `length`: what it says it is.
async fn read_body(
  body : &@io.Reader,
  length : String?,
  most~ : Int32 = MOST,
) -> Bytes? {
  let length = length.bind(@web.cast_int).unwrap_or(0)
  if length > most.to_int64() {
    return None
  }
  let parts = Buffer(size_hint=@cmp.maximum(length, 0).to_int())
  while body.read_some() is Some(part) {
    if parts.length() + part.length() > most {
      return None
    }
    parts.write_bytesview(part)
  }
  Some(parts.to_bytes())
}

///|
/// Whether an address is this machine's own, for itself.
fn is_loopback(addr : @socket.Addr) -> Bool {
  if addr.is_ipv6() {
    addr.to_string().has_prefix("[::1]:")
  } else {
    addr.ip() >> 24 == 127
  }
}

///|
/// Whether the request came from this machine, and not through a proxy on it. A proxy says who it's for. Anyone who
/// gets here without one says nothing, or what they like, so where the connection is from counts as well.
fn from_here(from : @socket.Addr, headers : Map[String, String]) -> Bool {
  is_loopback(from) &&
  (match headers.get("x-forwarded-for") {
    None => true
    Some(chain) =>
      chain
      .split(",")
      .all(a => @web.strip(a.to_owned()) is ("127.0.0.1" | "::1"))
  })
}

///|
/// Hands a live update to Navigator, which holds the pages' WebSockets. A page that misses one is
/// only out of date until it's next loaded, so a failure is noted and that's all.
async fn send(url : String, b : @app.Broadcast) -> Unit {
  let message : Json = { "stream": b.stream, "data": b.markup() }
  @async.with_timeout(1000, () => {
    ignore(
      @http.post(url, message.stringify(), headers={
        "Content-Type": "application/json",
      }),
    )
  }) catch {
    e if @async.is_being_cancelled() => raise e
    e => note("WARN", "live update not sent: \{e}")
  }
}

///|
fn method_name(m : @http.RequestMethod) -> String {
  match m {
    Get => "GET"
    Head => "HEAD"
    Post => "POST"
    Put => "PUT"
    Delete => "DELETE"
    Patch => "PATCH"
    _ => "OTHER"
  }
}

///|
/// Writes the files that came with a request. As in Rails, what's in the database is saved by then.
async fn keep(asked : Asked, answer : @app.Answer) -> @app.Answer {
  for file in answer.response.keep {
    let (path, data) = file
    if path.rev_find("/") is Some(i) {
      @fs.mkdir(path[:i], recursive=true, allow_exist=true)
    }
    @fs.write_file(path, data) catch {
      e if @async.is_being_cancelled() => raise e
      e => {
        asked.problem("\{path} not written: \{e}")
        return {
          ..answer,
          response: @web.Response::text(
            "Everything but the file was saved. The file couldn't be kept.",
            status=500,
          ),
        }
      }
    }
  }
  answer
}

///|
/// Sends a file, or the part of it that was asked for.
async fn send_file(
  conn : @http.ServerConnection,
  head : Bool,
  file : String,
  asked : String?,
  headers : Map[@http.CaseInsensitiveString, String],
) -> (Int32, Int64) {
  let f = @fs.open(file, mode=ReadOnly)
  defer f.close()
  let size = f.size()
  headers["Accept-Ranges"] = "bytes"
  let part = @web.byte_range(asked, size) catch {
    _ => {
      headers["Content-Range"] = "bytes */\{size}"
      conn.send_response(416, "", extra_headers=headers)
      return (416, 0)
    }
  }
  guard part is Some((from, to)) else {
    conn.send_response(200, "", extra_headers=headers)
    if !head {
      conn.write_reader(f)
    }
    return (200, if head { 0 } else { size })
  }
  headers["Content-Range"] = "bytes \{from}-\{to}/\{size}"
  conn.send_response(206, "", extra_headers=headers)
  let mut at = from
  while !head && at <= to {
    let left = to - at + 1
    let most = if left < 65536 { left.to_int() } else { 65536 }
    conn.write(f.read_exactly_at(most, position=at))
    at += most.to_int64()
  }
  (206, if head { 0 } else { to - from + 1 })
}

///|
/// What Typst needs, as the print server asks for it: each file's name and its contents in base 64.
async fn bundle(response : @web.Response) -> @web.Response {
  let files : Map[String, Json] = {
    "data.json": Json::string(@base64.encode(@utf8.encode(response.body))),
  }
  for name, path in Map::from_array(response.print) {
    files[name] = Json::string(@base64.encode(@fs.read_file(path).binary()))
  }
  for name, bytes in Map::from_array(response.sent) {
    files[name] = Json::string(@base64.encode(bytes))
  }
  { ..response, body: Json::object(files).stringify(), print: [], }
}

///|
/// The sheets of a workbook: by name, with rows that have the same headings. Those without any are left out.
fn sheets(data : Json) -> Array[@xlsx.Sheet] {
  guard data is Object(data) else { return [] }
  let cell = (value : Json) => {
    match value {
      Null => @xlsx.Cell::Empty
      Number(n, ..) => @xlsx.Cell::Number(n)
      String(text) => @xlsx.Cell::Text(text)
      other => @xlsx.Cell::Text(other.stringify())
    }
  }
  data
  .to_array()
  .filter_map(sheet => {
    guard sheet.1 is Array([Object(first), ..] as rows) else { return None }
    let headings = first.keys().to_array()
    let rows = rows.filter_map(row => {
      if row is Object(row) {
        Some(headings.map(h => cell(row.get(h).unwrap_or(Json::null()))))
      } else {
        None
      }
    })
    Some({
      name: sheet.0,
      rows: [headings.map(h => @xlsx.Cell::Text(h)), ..rows],
    })
  })
}

///|
/// Typst can't make a PDF of this.
suberror Unprintable {
  Unprintable(String)
}

///|
/// The PDF itself, for when there's no print server in front.
async fn pdf(response : @web.Response, tagged~ : Bool) -> Bytes {
  let dir = @fs.tmpdir(prefix="moon-river-")
  defer (@fs.rmdir(dir, recursive=true) catch { _ => () })
  @fs.write_file("\{dir}/data.json", @utf8.encode(response.body))
  for name, path in Map::from_array(response.print) {
    @fs.write_file("\{dir}/\{name}", @fs.read_file(path).binary())
  }
  let args = ["compile", "--root", dir, "--font-path", dir]
  if !tagged {
    args.push("--no-pdf-tags")
  }
  for name, bytes in Map::from_array(response.sent) {
    @fs.write_file("\{dir}/\{name}", bytes)
    // What's in a PDF can't be newer than the PDF itself.
    if bytes.has_prefix(b"%PDF-2") {
      args.append(["--pdf-standard", "2.0"])
    }
  }
  args.append(["\{dir}/main.typ", "\{dir}/output.pdf"])
  let (code, said) = @process.collect_output_merged(
    env("TYPST").unwrap_or("typst"),
    args,
  )
  if code != 0 {
    raise Unprintable(said.text())
  }
  @fs.read_file("\{dir}/output.pdf").binary()
}

///|
/// Takes connections for as long as the program runs. The library's own loop ends, and the program with it, if one
/// can't be taken: when this has as many files and connections open as it may, say. This one waits for some to close.
async fn run(
  server : @http.Server,
  background : @async.TaskGroup[Unit],
  f : async (Asked, &@io.Reader, @http.ServerConnection) -> Unit,
) -> Unit {
  let mut full = false
  for ;; {
    // (The connection's own `client_addr` is the address that's listened on, not the client's.)
    let (conn, from) = server.accept() catch {
      e if @async.is_being_cancelled() => raise e
      e => {
        if !full {
          note("WARN", "no more connections for now: \{e}")
        }
        full = true
        @async.sleep(100)
        continue
      }
    }
    full = false
    // What goes wrong with one connection ends that one only.
    background.spawn_bg(allow_failure=true, () => {
      defer conn.close()
      for ;; {
        let asked = Asked::new(from, conn.read_request())
        f(asked, conn, conn) catch {
          e if @async.is_being_cancelled() => raise e
          e => {
            // As nginx has it: they left before the answer was all there.
            if !(e is Gone) {
              asked.status = 499
              if asked.reason == "" {
                asked.reason = clipped("not answered: \{e}", 1000)
              }
            }
            asked.done()
            raise e
          }
        }
        asked.done()
      }
    })
  }
}

///|
/// This connection isn't for requests any more.
suberror Gone {
  Gone
}

///|
/// What this program serves.
priv enum Sites {
  One(@app.Site)
  Many(Events)
}

///|
async fn main {
  let args = @env.args()
  if args.contains("--help") {
    println(
      "moon-river [--no-login]: serves the event in RAILS_APP_DB, or all those in EVENTS_FROM, on LISTEN:PORT (127.0.0.1:3000).\nmoon-river --admin: says which host has which event, there. See docs/DEVELOPING.md.",
    )
    return
  }
  let login = !args.contains("--no-login")
  let port = env("PORT").unwrap_or("3000")
  let listen = env("LISTEN").unwrap_or("127.0.0.1")
  let address = @socket.Addr::parse("\{listen}:\{port}") catch {
    _ =>
      fail(
        "LISTEN is \{listen}, and PORT \{port}: it has to be an address, such as 0.0.0.0, or [::] for IPv6",
      )
  }
  if !login && !is_loopback(address) {
    fail(
      "--no-login is only for this machine, and LISTEN is \{listen}: anyone could change the events",
    )
  }
  if args.contains("--admin") {
    admin_main(address)
    return
  }
  let (sites, volume) = match env("EVENTS_FROM") {
    Some(from) => {
      let volume = match env("RAILS_DB_VOLUME") {
        Some(volume) => volume
        None if from == "cloud" => @fs.tmpdir(prefix="moon-river-events-")
        // No copies: what's there is used, and changed.
        None => from
      }
      (Many(many_events(login~, from, volume)), volume)
    }
    None => {
      let volume = env("RAILS_DB_VOLUME").unwrap_or("db")
      (One(one_event(login~, volume)), volume)
    }
  }
  let assets = env("RAILS_RELATIVE_URL_ROOT").unwrap_or("")
  let logins = Logins::new("\{volume}/htpasswd")
  let broadcast_url = env("TURBO_CABLE_BROADCAST_URL")
  let server = @http.Server(address, reuse_addr=true)
  match sites {
    One(site) =>
      say("\{site.name} on http://\{listen}:\{port}\{site.root}/studios")
    Many(events) =>
      say(
        "\{events.listed.length() - (if events.demo is Some(_) { 1 } else { 0 })} events on http://\{listen}:\{port}\{assets}/, in \{volume}",
      )
  }
  // As showcase does, only on Fly.io: elsewhere what's sent stays on the machine it was sent to.
  // A trial's files never do.
  let sending = if env("FLY_REGION") is Some(_) && sites is One(site) {
    site.cloud
  } else {
    None
  }
  // Navigator holds the pages' WebSockets if it's in front. If not, they're held here.
  let live = if broadcast_url is None { Some(Live::new()) } else { None }
  let home = if sites is Many({ home: Some(home), .. }) {
    Some(home)
  } else {
    None
  }
  // Told to stop, it takes no more requests, and what hasn't been sent home is.
  errdefer @async.protect_from_cancel(() => {
    if home is Some(home) {
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => log.run())
        home.stop()
        if log.kept is Some(kept) {
          kept.stop()
        }
        // For the log to be written.
        @async.sleep(20)
      }) catch {
        _ => ()
      }
    }
  })
  @async.with_task_group() <| background => {
    log.start(background)
    if home is Some(home) {
      background.spawn_bg(no_wait=true, () => home.run())
      if home.admin is Some(admin) && sites is Many(events) {
        background.spawn_bg(no_wait=true, () => home.follow(admin, events))
        background.spawn_bg(no_wait=true, () => events.settle_all(home, live))
      }
    }
    run(server, background) <| ((asked, body, conn) => {
      let request = asked.request
      let path = @web.cut(request.path, "?").0
      if request.meth is (Get | Head) && path == "/robots.txt" {
        asked.quiet = true
        asked.sent(200, ROBOTS.length().to_int64())
        conn.send_response(200, "OK", extra_headers={
          "Content-Type": "text/plain; charset=utf-8",
        })
        if request.meth is Get {
          conn.write_string(ROBOTS)
        }
        conn.end_response()
        return
      }
      if request.meth is (Get | Head) &&
        (path == "/health" || path == "\{assets}/health") {
        asked.quiet = true
        let health : Map[String, Json] = match home {
          Some(home) => home.health()
          // A trial has nothing to send.
          None => { "ok": true, "host": null }
        }
        log.health(health)
        health["build"] = Json::string(BUILD)
        let status = if health["ok"] is True { 200 } else { 503 }
        let said = Json::object(health).stringify()
        asked.sent(status, said.length().to_int64())
        conn.send_response(status, "", extra_headers={
          "Content-Type": "application/json",
          "Cache-Control": "no-store",
        })
        if request.meth is Get {
          conn.write_string(said)
        }
        conn.end_response()
        return
      }
      if request.meth is Get &&
        static_file(assets, path) is Some((file, kind)) &&
        @fs.exists(file) {
        let f = @fs.open(file, mode=ReadOnly)
        defer f.close()
        asked.quiet = true
        asked.sent(200, f.size())
        conn
        ..send_response(200, "OK", extra_headers={ "Content-Type": kind })
        ..write_reader(f)
        .end_response()
        return
      }
      if request.meth is (Get | Head) &&
        documentation(
          match sites {
            One(site) => site
            Many(events) => events.common
          },
          path,
        )
        is Some(response) {
        let out : Map[@http.CaseInsensitiveString, String] = Map([])
        for h in response.headers {
          out[h.0] = h.1
        }
        let bytes = if request.meth is Get {
          @utf8.encode(response.body)
        } else {
          b""
        }
        asked.sent(response.status, bytes.length().to_int64())
        conn.send_response(response.status, "", extra_headers=out)
        conn.write(bytes)
        conn.end_response()
        return
      }
      // What goes wrong in a browser. showcase's pages have the one address for it, wherever they are.
      if request.meth is Post &&
        (
          path == "/showcase/events/console" ||
          path == "\{assets}/events/console"
        ) {
        asked.quiet = true
        let headers : Map[String, String] = Map([])
        for name, value in request.headers {
          headers[name.to_string().to_lower()] = value
        }
        let said = read_body(body, headers.get("content-length"), most=16_384)
        let status = match said {
          None => 413
          Some(_) if (@web.Request::new("POST", path, headers, b"") catch {
              _ => return
            }).is_forged() => 403
          Some(said) => {
            asked.from_browser(@utf8.decode_lossy(said))
            202
          }
        }
        asked.sent(status, 0)
        conn
        ..send_response(status, "", extra_headers={
          "Content-Type": "application/json",
        })
        ..write_string("{\"result\":\"OK\"}")
        .end_response()
        return
      }
      if live is Some(live) && is_upgrade(request) {
        if sites is Many(events) &&
          events.path_of(path) is Some(at) &&
          !events.is_here(at) {
          asked.sent(503, 0)
          let why : Map[@http.CaseInsensitiveString, String] = {
            "Retry-After": "2",
          }
          why[NOT_HERE] = "1"
          conn..send_response(503, "", extra_headers=why).end_response()
          return
        }
        match sites {
          One(site) if path == site.cable.unwrap_or("\{site.root}/cable") => {
            asked.event = site.name
            asked.sent(101, 0)
            live.serve(request, conn, site.name, () => site.heat_now())
            raise Gone
          }
          Many(events) if events.path_of(path) is Some(at) &&
            path == "\{assets}/\{at}/cable" => {
            // The event needn't stay open for as long as its pages do.
            asked.event = events.listed[at].name
            asked.sent(101, 0)
            live.serve(request, conn, events.listed[at].name, () => {
              let event = events.enter(at)
              defer event.done()
              event.site.heat_now()
            })
            raise Gone
          }
          _ => ()
        }
      }
      let mut opened : (Events, Opened)? = None
      let (site, done) = match sites {
        One(site) => (site, () => ())
        Many(events) => {
          let plain = (status, text) => {
            asked.sent(status, 0)
            conn
            ..send_response(status, "", extra_headers={
              "Content-Type": "text/plain; charset=utf-8",
            })
            ..write_string(text)
            .end_response()
          }
          if events.path_of(path) is Some(at) {
            let event = events.enter(at) catch {
              e if @async.is_being_cancelled() => raise e
              Soon | At(_) as e => {
                elsewhere(e, asked, request, conn)
                return
              }
              Missing(name) => {
                asked.problem(
                  "\{name} is in the index, but there's no database",
                )
                plain(404, "This event's database isn't there.")
                return
              }
              e => {
                asked.problem("\{at} not opened: \{e}")
                plain(503, "This event can't be opened now.")
                return
              }
            }
            if event.due is Some(_) {
              opened = Some((events, event))
            }
            (event.site, () => event.done())
          } else if home is Some({ admin: Some(_), .. }) &&
            request.headers.get("x-event") is Some(_) {
            // The front says that it's an event of this host's, which hasn't heard of it yet.
            elsewhere(Soon, asked, request, conn)
            return
          } else {
            // The pages about all of them.
            (events.common, () => ())
          }
        }
      }
      defer done()
      asked.event = if site.is_index() { "" } else { site.name }
      let headers : Map[String, String] = Map([])
      for name, value in request.headers {
        headers[name.to_string().to_lower()] = value
      }
      // What may change an event that's sent home is noted first, in case this ends before it can be sent.
      let writing = if opened
        is Some(({ home: Some(home), .. }, { due: Some(due), .. })) &&
        !(request.meth is (Get | Head)) {
        home.before(due) catch {
          Shut => {
            elsewhere(Soon, asked, request, conn)
            return
          }
          e => raise e
        }
        Some((home, due))
      } else {
        None
      }
      // (At the very end, as files may still be sent after the answer.)
      defer (if writing is Some((home, due)) { home.over(due) })
      let answer = {
        defer (if opened is Some((events, event)) { events.look(event) })
        answer(asked, site, sites, logins, request, path, headers, body)
      }
      if live is Some(live) {
        // Before anything waits, so that of two heats started at once the one saved last is told last.
        for b in answer.broadcasts {
          live.tell(b, background)
        }
      }
      // Such as a picture that was never copied to this machine.
      let missing = answer.response.file is Some(file) && !@fs.exists(file)
      let answer = if missing {
        { ..answer, response: @web.Response::text("Not found", status=404), }
      } else {
        answer
      }
      let answer = keep(asked, answer)
      if !answer.response.print.is_empty() && !path.has_suffix(".typst") {
        let tagged = request.path.contains("tagged=true")
        try pdf(answer.response, tagged~) catch {
          e if @async.is_being_cancelled() => raise e
          Unprintable(why) if answer.response.instead != "" => {
            asked.problem("not printed: \{why}")
            asked.sent(422, 0)
            conn
            ..send_response(422, "", extra_headers={
              "Content-Type": "text/html; charset=utf-8",
            })
            ..write_string(answer.response.instead)
            .end_response()
          }
          e => {
            asked.problem("not printed: \{e}")
            asked.sent(500, 0)
            conn
            ..send_response(500, "", extra_headers={
              "Content-Type": "text/plain; charset=utf-8",
            })
            ..write_string("This couldn't be printed. Is Typst installed here?")
            .end_response()
          }
        } noraise {
          bytes => {
            asked.sent(200, bytes.length().to_int64())
            conn
            ..send_response(200, "", extra_headers={
              "Content-Type": "application/pdf",
              "Cache-Control": "no-store",
            })
            ..write(bytes)
            .end_response()
          }
        }
        return
      }
      if path.has_suffix(".xlsx") && answer.response.status == 200 {
        let bytes = @xlsx.write(sheets(@json.parse(answer.response.body)))
        asked.sent(200, bytes.length().to_int64())
        conn
        ..send_response(200, "", extra_headers={
          "Content-Type": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
          "Cache-Control": "no-store",
        })
        ..write(bytes)
        .end_response()
        return
      }
      let answer = if answer.response.print.is_empty() {
        answer
      } else {
        { ..answer, response: bundle(answer.response), }
      }
      let out : Map[@http.CaseInsensitiveString, String] = Map([])
      for h in answer.response.headers {
        out[h.0] = h.1
      }
      if !answer.response.zip.is_empty() {
        let (status, size) = send_zip(
          conn,
          request.meth is Head,
          answer.response.zip,
          out,
        )
        asked.sent(status, size)
      } else if answer.response.file is Some(file) {
        let (status, size) = send_file(
          conn,
          request.meth is Head,
          file,
          headers.get("range"),
          out,
        )
        asked.sent(status, size)
      } else {
        let bytes = if request.meth is Head {
          b""
        } else {
          @utf8.encode(answer.response.body)
        }
        asked.sent(answer.response.status, bytes.length().to_int64())
        conn.send_response(answer.response.status, "", extra_headers=out)
        conn.write(bytes)
      }
      conn.end_response()
      let sending = if opened is Some(_) { site.cloud } else { sending }
      if sending is Some(sign) && !answer.response.keep.is_empty() {
        // It's not closed while its songs are sent.
        if opened is Some((_, event)) {
          event.users += 1
          // (That it's sent is noted in it.)
          if event.due is Some(due) {
            due.writing += 1
          }
        }
        background.spawn_bg(allow_failure=true, () => {
          // That they're there is a change too.
          defer (if opened is Some((events, event)) {
            events.look(event)
            event.done()
            if events.home is Some(home) && event.due is Some(due) {
              home.over(due)
            }
          })
          upload(site, sign) catch {
            e if @async.is_being_cancelled() => raise e
            e => note("ERROR", "songs not sent to the cloud: \{e}")
          }
        })
      }
      if broadcast_url is Some(url) {
        for b in answer.broadcasts {
          send(url, b)
        }
      }
    })
  }
}

///|
async fn answer(
  asked : Asked,
  site : @app.Site,
  sites : Sites,
  logins : Logins,
  request : @http.Request,
  path : String,
  headers : Map[String, String],
  body : &@io.Reader,
) -> @app.Answer {
  let plain = (response : @web.Response) => {
    ({ response, broadcasts: [], } : @app.Answer)
  }
  // Before reading what might be a large body from someone who isn't signed in.
  let user = if site.auth is Some(auth) &&
    auth.owner != "Demo" &&
    !site.is_public(path) {
    match headers.get("authorization") {
      Some(h) =>
        match logins.check(h) {
          Some(user) => {
            asked.user = user
            Some(user)
          }
          None => {
            asked.reason = "the name or password is wrong"
            return plain(@web.ask_to_sign_in())
          }
        }
      None => {
        asked.reason = "no password given"
        return plain(@web.ask_to_sign_in())
      }
    }
  } else {
    None
  }
  guard read_body(body, headers.get("content-length")) is Some(bytes) else {
    asked.reason = "too large"
    return plain(
      @web.Response::text(
        "That's too large to send: 150 MB at most, so send songs a few at a time.",
        status=413,
      ),
    )
  }
  let whole = request
  let request = @web.Request::new(
    method_name(request.meth),
    // A PDF is made from what Typst needs for it, which is what the site knows.
    if request.meth is Get && path.strip_suffix(".pdf") is Some(page) {
      "\{page}.typst\{request.path[path.length():]}"
    } else if request.meth is Get && path.strip_suffix(".xlsx") is Some(page) {
      "\{page}.json\{request.path[path.length():]}"
    } else {
      request.path
    },
    headers,
    bytes,
  ) catch {
    @web.BadRequest(what) => {
      asked.reason = what
      return plain(@web.Response::text("Bad request: \{what}", status=400))
    }
  }
  if log.kept is Some(_) && !(request.meth is "GET") {
    asked.more = request.sent(@web.cut(whole.path, "?").1.unwrap_or(""))
  }
  let access : @app.Access = { user, here: from_here(asked.from, headers), }
  let site = { ..site, report: why => asked.problem(why), }
  log.asking = asked.id
  // The one request that reads two events.
  if request.meth == "POST" &&
    path.has_suffix("/event/clone") &&
    site.index is Some(index) &&
    request.params.get("source") is Some(source) &&
    source != site.name &&
    @app.events_in(index)
    .iter()
    .find_first(e => e.path.replace_all(old="/", new="-") == source)
    is Some(event) {
    let (other, done) = sites.other(event.path, source)
    defer done()
    return asked.answered(() => { ..site, other, }.handle(request, access))
  }
  asked.answered(() => site.handle(request, access))
}

///|
/// Another event's database, if it's there, and what to call when done with it.
async fn Sites::other(
  self : Sites,
  path : String,
  name : String,
) -> (@db.Db?, () -> Unit) {
  match self {
    One(_) => {
      let file = "\{env("RAILS_DB_VOLUME").unwrap_or("db")}/\{name}.sqlite3"
      if !@fs.exists(file) {
        return (None, () => ())
      }
      let db = open_database(file)
      (Some(db), () => db.sql.close())
    }
    Many(events) => {
      let event = events.enter(path) catch {
        e if @async.is_being_cancelled() => raise e
        e => {
          note("ERROR", "\{path} not opened: \{e}")
          return (None, () => ())
        }
      }
      (Some(event.site.db), () => event.done())
    }
  }
}
