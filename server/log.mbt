// The log: one line of JSON for each request, and one for whatever goes wrong or is worth knowing. The names are those that
// Navigator and Rails use, so what collects and shows showcase's logs can do the same with these.
//   LOG=problems    only what goes wrong, and what the server itself does
//   LOG=sql         every query as well, without the values in it

///|
/// Lines yet to be written. Nothing waits for them, and they're written by one task: two at once would end the program.
priv struct Log {
  lines : Array[String]
  mut lost : Int32
  ready : @cond_var.Cond
  requests : Bool
  sql : Bool
  /// The request that's being answered. An answer is made without a pause, so there's only one.
  mut asking : String
  /// Queries since the program started, and the microseconds they took.
  mut queries : Int32
  mut querying : Double
  region : String
  /// What browsers have told of in this minute.
  mut minute : Int64
  mut told : Int32
  /// Where it's kept as well (logs.mbt), once that's known, and the last number that a request was given.
  mut kept : Kept?
  mut order : Int64
}

///|
let log : Log = {
  lines: [],
  lost: 0,
  ready: Cond(),
  requests: !(env("LOG") is Some("problems")),
  sql: env("LOG") is Some("sql"),
  asking: "",
  queries: 0,
  querying: 0,
  region: env("FLY_REGION").unwrap_or(""),
  minute: 0,
  told: 0,
  kept: None,
  order: 0,
}

///|
/// The most lines to keep if they can't be written as fast as they come.
const KEPT = 10_000

///|
/// How long a request may take before that's worth a line, in milliseconds.
const SLOW = 1000L

///|
/// The most that's written of what browsers tell in a minute, from all of them.
const TOLD = 60

///|
/// `printed` and `kept` say where it goes, and `more` is only for the log that's kept.
fn Log::write(
  self : Log,
  line : Map[String, Json],
  printed~ : Bool = true,
  kept~ : Bool = true,
  more~ : Map[String, Json] = Map([]),
) -> Unit {
  let whole : Map[String, Json] = {
    "@timestamp": Json::string(stamp(@env.now().reinterpret_as_int64())),
  }
  for name, value in line {
    if !(value is String("")) {
      whole[name] = value
    }
  }
  whole["build"] = Json::string(BUILD)
  if self.region != "" {
    whole["region"] = Json::string(self.region)
  }
  if printed {
    if self.lines.length() >= KEPT {
      self.lost += 1
    } else {
      self.lines.push(Json::object(whole).stringify())
      self.ready.signal()
    }
  }
  if kept && self.kept is Some(kept) {
    for name, value in more {
      if !(value is String("")) {
        whole[name] = value
      }
    }
    if kept.lines.length() >= KEPT {
      kept.no_room([""], "there's too much at once")
    } else {
      kept.lines.push(Json::object(whole).stringify())
      kept.ready.signal()
    }
  }
}

///|
/// The next number for something that's done to an event. They only go up, also after a restart, so what was asked can be
/// asked again in the order that it was answered in, and a copy of an event says which of it it has. Microseconds, as a rule.
fn Log::next(self : Log) -> String {
  self.order = @cmp.maximum(self.order + 1, clock() * 1000)
  self.order.to_string().pad_start(16, '0')
}

///|
/// Writes what there is, for as long as the program runs.
async fn Log::run(self : Log) -> Unit {
  for ;; {
    while self.lines.is_empty() {
      self.ready.wait()
    }
    let lines = self.lines.copy()
    self.lines.clear()
    if self.lost > 0 {
      let lost = self.lost
      self.lost = 0
      note("WARN", "\{lost} lines were left out of this log")
    }
    @stdio.stdout.write(lines.join("\n") + "\n") catch {
      e if @async.is_being_cancelled() => raise e
      // Nobody's reading. The events matter more.
      _ => ()
    }
  }
}

///|
/// 2026-12-30T00:05:48.433Z, from milliseconds.
fn stamp(now : Int64) -> String {
  let at = @cloud.moment(now / 1000)
  "\{at[:4]}-\{at[4:6]}-\{at[6:11]}:\{at[11:13]}:\{at[13:15]}.\{(now % 1000).to_string().pad_start(3, '0')}Z"
}

///|
/// Something about the server itself.
fn note(
  severity : String,
  message : String,
  more~ : Map[String, Json] = Map([]),
) -> Unit {
  log.write(more~, {
    "severity": Json::string(severity),
    "message": Json::string(message),
    "source": "moon-river",
  })
}

///|
fn say(message : String, more~ : Map[String, Json] = Map([])) -> Unit {
  note("INFO", message, more~)
}

///|
/// As much of a text as belongs in a log.
fn clipped(text : String, most : Int32) -> String {
  if text.length() <= most {
    text
  } else {
    String::from_array(text.iter().take(most).collect()) + "…"
  }
}

///|
/// An address, without what would let someone else in, and no longer than belongs in a log.
fn clean(address : String) -> String {
  clipped(@web.clean(address), 1000)
}

///|
/// A request, and what's to be said of it.
priv struct Asked {
  id : String
  started : Int64
  request : @http.Request
  from : @socket.Addr
  mut user : String
  mut event : String
  mut status : Int32
  mut size : Int64
  /// Why it failed, if it did.
  mut reason : String
  mut queries : Int32
  mut querying : Double
  /// It's not worth a line if it went well: a script, say.
  mut quiet : Bool
  /// It's answered when there's something to say, so it isn't slow.
  mut waits : Bool
  /// What it sent, for the log that's kept, and its place among what was answered.
  mut more : Map[String, Json]
}

///|
fn Asked::new(from : @socket.Addr, request : @http.Request) -> Asked {
  let given = request.headers.get("x-request-id").unwrap_or("")
  let id = String::from_array(
    given
    .iter()
    .filter(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-'))
    .take(64)
    .collect(),
  )
  {
    id: if id == "" {
      new_key()
    } else {
      id
    },
    started: @async.now(),
    request,
    from,
    user: "-",
    event: "",
    status: 0,
    size: 0,
    reason: "",
    queries: 0,
    querying: 0,
    quiet: false,
    waits: false,
    more: Map([]),
  }
}

///|
fn Asked::sent(self : Asked, status : Int32, size : Int64) -> Unit {
  self.status = status
  self.size = size
}

///|
/// Has the app answer, and counts what it asks of databases. Nothing else runs meanwhile, so it's all for this request.
fn Asked::answered(self : Asked, f : () -> @app.Answer) -> @app.Answer {
  self.more["order"] = Json::string(log.next())
  let (queries, querying) = (log.queries, log.querying)
  let answer = f()
  self.queries += log.queries - queries
  self.querying += log.querying - querying
  let response = answer.response
  let kind = response.headers
    .iter()
    .find_first(h => h.0.to_lower() == "content-type")
    .map(h => h.1)
    .unwrap_or("")
  if self.reason == "" && response.status >= 400 && response.status != 404 {
    if response.status == 401 {
      self.reason = "not allowed, so asked to sign in"
    } else if kind.has_prefix("text/plain") ||
      kind.has_prefix("application/json") {
      self.reason = clipped(response.body, 200)
    } else if response.status == 422 {
      // The page says why, which may name people.
      self.reason = "the form was shown again, with what's wrong"
    }
  }
  answer
}

///|
/// Something that went wrong with it.
fn Asked::problem(
  self : Asked,
  message : String,
  severity~ : String = "ERROR",
) -> Unit {
  if severity == "ERROR" && self.reason == "" {
    self.reason = clipped(message, 1000)
  }
  log.write({
    "severity": Json::string(severity),
    "message": Json::string(
      clipped(
        "\{method_name(self.request.meth)} \{clean(self.request.path)}: \{message}",
        3000,
      ),
    ),
    "source": "moon-river",
    "tenant": Json::string(self.event),
    "remote_user": Json::string(self.user),
    "request_id": Json::string(self.id),
  })
}

///|
/// It's been answered, or never will be.
fn Asked::done(self : Asked) -> Unit {
  let took = @async.now() - self.started
  let socket = self.status == 101
  if took >= SLOW && !socket && !self.waits {
    self.problem(
      "took \{seconds(took)} s, \{micro(self.querying)} of it for \{self.queries} queries",
      severity="WARN",
    )
  }
  if self.quiet && self.status < 400 {
    return
  }
  let header = name => self.request.headers.get(name).unwrap_or("")
  let from = header("x-forwarded-for")
  log.write(printed=log.requests, more=self.more, {
    "client_ip": Json::string(
      if from == "" {
        self.from.to_string()
      } else {
        clipped(from, 200)
      },
    ),
    "remote_user": Json::string(self.user),
    "method": Json::string(method_name(self.request.meth)),
    "uri": Json::string(clean(self.request.path)),
    "status": Json::number(self.status.to_double()),
    "body_bytes_sent": Json::number(self.size.to_double()),
    "request_id": Json::string(self.id),
    "request_time": Json::string(seconds(took)),
    "queries": Json::number(self.queries.to_double()),
    "query_time": Json::string(micro(self.querying)),
    "reason": Json::string(self.reason),
    "referer": Json::string(clean(header("referer"))),
    "user_agent": Json::string(clipped(header("user-agent"), 300)),
    "fly_request_id": Json::string(clipped(header("fly-request-id"), 100)),
    "tenant": Json::string(self.event),
    "response_type": if socket {
      "websocket"
    } else {
      ""
    },
  })
}

///|
fn seconds(ms : Int64) -> String {
  "\{ms / 1000}.\{(ms % 1000).to_string().pad_start(3, '0')}"
}

///|
/// Seconds, from microseconds: most queries take less than a millisecond.
fn micro(us : Double) -> String {
  let us = us.to_int64()
  "\{us / 1_000_000}.\{(us % 1_000_000).to_string().pad_start(6, '0')}"
}

///|
/// What a browser says went wrong there. Anyone may say so, so there's a limit.
fn Asked::from_browser(self : Asked, said : String) -> Unit {
  let minute = @async.now() / 60_000
  if minute != log.minute {
    if log.told > TOLD {
      note("WARN", "\{log.told - TOLD} more from browsers weren't written")
    }
    log.minute = minute
    log.told = 0
  }
  let said = @json.parse(said) catch { _ => return }
  guard said is { "type": String(kind), "value"? : value, "location"? : at, .. } &&
    kind is ("exception" | "promiseRejection" | "error" | "warn") else {
    return
  }
  log.told += 1
  if log.told > TOLD {
    return
  }
  let value = match value {
    Some(String(text)) => text
    Some(other) => other.stringify()
    None => ""
  }
  let at = match at {
    Some(String(at)) => clean(at)
    _ => ""
  }
  log.write({
    "severity": if kind == "warn" {
      "WARN"
    } else {
      "ERROR"
    },
    "message": Json::string("browser \{kind}: \{clipped(value, 2000)}"),
    "source": "browser",
    "location": Json::string(at),
    "user_agent": Json::string(
      clipped(self.request.headers.get("user-agent").unwrap_or(""), 300),
    ),
    "request_id": Json::string(self.id),
  })
}

///|
/// A database whose queries are counted, and logged if that's wanted. What's asked for isn't: it's people's names, and what they pay.
priv struct Logged {
  sql : &@db.Sql
}

///|
impl @db.Sql for Logged with fn query(self, sql, args) {
  let started = @bench.monotonic_clock_start()
  // One that fails took its time as well: waiting for another program's, say.
  let mut took = 0.0
  let rows = {
    defer {
      took = @bench.monotonic_clock_end(started)
      log.queries += 1
      log.querying += took
    }
    self.sql.query(sql, args)
  }
  if log.sql {
    log.write(kept=false, {
      "severity": "DEBUG",
      "message": Json::string(
        "SQL (\{micro(took)} s, \{rows.length()} rows) \{sql}",
      ),
      "source": "moon-river",
      "request_id": Json::string(log.asking),
    })
  }
  rows
}

///|
impl @db.Sql for Logged with fn close(self) {
  self.sql.close()
}

///|
fn open_database(path : String) -> @db.Db raise {
  let db = @native.open(path)
  { ..db, sql: Logged::{ sql: db.sql, }, }
}
