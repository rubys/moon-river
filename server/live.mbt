// Live updates, to the pages that are open: this program's own WebSockets, for when Navigator isn't in front to hold them.
// It says what Navigator says, so the pages' scripts (live/) are the same with either, and a little more: what's so
// now, to a page that has just joined. Only the latest of each kind is ever kept for a page, however slow it is.

///|
/// The least time between two tellings that scores have changed: each has every page of scores ask for them again.
const SCORES_APART = 1000L

///|
/// How long a page may take to be sent something, before it's let go. It'll come back.
const SLOWEST = 10_000

///|
/// The most a page may say at once. It only ever names a stream.
const LONGEST = 4096

///|
/// What an event has that changes: `current-heat-NAME` or `live-scores-NAME`.
priv struct Stream {
  pages : Map[Int32, Listener]
  /// When it last changed, as far as this program knows: when it started, if it hasn't since.
  mut changed : Int64
  mut told : Int64
  mut latest : String
  /// Whether it's to be told once enough time has passed.
  mut waiting : Bool
}

///|
/// A page that's open.
priv struct Listener {
  /// What it's yet to be sent, by what kind of thing it is, so that a later one takes an earlier one's place.
  unsent : Map[String, String]
  ready : @cond_var.Cond
  /// Its event isn't here any more.
  mut left : Bool
}

///|
priv struct Live {
  streams : Map[String, Stream]
  started : Int64
  /// Milliseconds between pings. A page that says nothing for two of them is gone.
  ping : Int32
  mut joined : Int32
}

///|
fn Live::new() -> Live {
  {
    streams: Map([]),
    started: @async.now(),
    ping: env("LIVE_PING").bind(@web.cast_int).unwrap_or(30_000).to_int(),
    joined: 0,
  }
}

///|
fn Live::stream(self : Live, name : String) -> Stream {
  match self.streams.get(name) {
    Some(stream) => stream
    None => {
      let stream : Stream = {
        pages: Map([]),
        changed: self.started,
        told: 0,
        latest: "",
        waiting: false,
      }
      self.streams[name] = stream
      stream
    }
  }
}

///|
fn Listener::say(self : Listener, kind : String, message : Json) -> Unit {
  self.unsent[kind] = message.stringify()
  self.ready.signal()
}

///|
/// Tells the pages that are open. Nothing here waits, so that what's saved first is told first.
fn Live::tell(
  self : Live,
  update : @app.Broadcast,
  background : @async.TaskGroup[Unit],
) -> Unit {
  let stream = self.stream(update.stream)
  let now = @async.now()
  stream.changed = now
  stream.latest = update.markup()
  if stream.waiting {
    return
  }
  let wait = if update.stream.has_prefix("live-scores-") {
    stream.told + SCORES_APART - now
  } else {
    0
  }
  if wait <= 0 {
    stream.send(update.stream)
  } else {
    stream.waiting = true
    background.spawn_bg(no_wait=true, () => {
      @async.sleep(wait.to_int())
      stream.waiting = false
      stream.send(update.stream)
    })
  }
}

///|
fn Stream::send(self : Stream, name : String) -> Unit {
  self.told = @async.now()
  for _, page in self.pages {
    page.say(name, { "type": "message", "stream": name, "data": self.latest })
  }
}

///|
/// Lets go of the pages of an event that has moved. They come back, and are sent to where it is.
fn Live::leave(self : Live, name : String) -> Unit {
  for stream in ["current-heat-\{name}", "live-scores-\{name}"] {
    if self.streams.get(stream) is Some(known) {
      for _, page in known.pages {
        page.left = true
        page.ready.signal()
      }
    }
  }
}

///|
/// Whether this asks for a WebSocket.
fn is_upgrade(request : @http.Request) -> Bool {
  request.meth is Get &&
  request.headers.get("upgrade") is Some(to) &&
  to.to_lower() == "websocket"
}

///|
/// Serves a page of the event `name` for as long as it's open. `heat` gives the heat that's on now.
async fn Live::serve(
  self : Live,
  request : @http.Request,
  conn : @http.ServerConnection,
  name : String,
  heat : async () -> @app.Broadcast,
) -> Unit {
  let ws = @websocket.Conn::from_http_server(request, conn)
  defer ws.close()
  let page : Listener = { unsent: Map([]), ready: Cond(), left: false, }
  self.joined += 1
  let id = self.joined
  let streams = ["current-heat-\{name}", "live-scores-\{name}"]
  defer streams.each(s => self.stream(s).pages.remove(id))
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      for ;; {
        while page.unsent.iter2().next() is Some((kind, message)) {
          page.unsent.remove(kind)
          @async.with_timeout(SLOWEST, () => ws.send_text(message))
        }
        page.ready.wait()
        if page.left {
          raise Gone
        }
      }
    })
    group.spawn_bg(() => {
      for ;; {
        @async.sleep(self.ping)
        page.say("ping", { "type": "ping" })
      }
    })
    for ;; {
      let said = @async.with_timeout(self.ping * 2, () => hear(ws))
      let said = @json.parse(said) catch { _ => continue }
      match said {
        { "type": "subscribe", "stream": String(stream), .. } if streams.contains(
            stream,
          ) => {
          // Joined before it's told what's so, or it could miss what changes between.
          let known = self.stream(stream)
          known.pages[id] = page
          page.say("joined \{stream}", {
            "type": "subscribed",
            "stream": stream,
            "age": (@async.now() - known.changed).to_double(),
          })
          if stream == streams[0] {
            let now = heat()
            page.say(stream, {
              "type": "message",
              "stream": stream,
              "data": now.markup(),
              "now": true,
            })
          }
        }
        { "type": "unsubscribe", "stream": String(stream), .. } if streams.contains(
            stream,
          ) => self.stream(stream).pages.remove(id)
        _ => ()
      }
    }
  }) catch {
    e if @async.is_being_cancelled() => raise e
    // It left, or was let go. Its script comes back if the page is still there.
    _ => ()
  }
}

///|
/// The next thing the page says.
async fn hear(ws : @websocket.Conn) -> String {
  let message = ws.recv()
  let said = Buffer()
  while message.read_some() is Some(part) {
    said.write_bytesview(part)
    if said.length() > LONGEST {
      fail("too long")
    }
  }
  @utf8.decode(said.to_bytes())
}
