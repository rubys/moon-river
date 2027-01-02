// The log, kept. Besides what's printed (log.mbt), a host that sends copies of its events home writes every line to its disk
// first, with what each request sent, and puts it in the cloud every minute: with an event's last copy, that's enough to
// have what came after it as well (bin/rebuild). What was sent is people's names and what they pay, so it's never printed,
// and the files need the same care as events. Each is a new one, and none ever takes the place of another.

///|
priv struct Kept {
  cloud : @cloud.Cloud
  host : String
  folder : String
  /// Milliseconds from a line until it's sent, how long after that it's a problem, and the first wait after a failure.
  soon : Int64
  late : Int64
  retry : Int64
  /// Lines that aren't on the disk yet.
  lines : Array[String]
  /// The file that's being written, from when it is, in milliseconds since 1970, and how long it is.
  mut file : String
  mut since : Int64
  mut size : Int64
  /// Files that are finished and not known to be in the cloud, the oldest first, and how large they are.
  waiting : Array[(String, Int64)]
  /// Lines that there was no room for, since when it began to fail, or -1.
  mut lost : Int32
  mut failures : Int32
  /// Not before this, after a failure.
  mut next : Int64
  /// Held while a file is written, so that none is sent that isn't whole.
  writing : @async.Mutex
  ready : @cond_var.Cond
  stir : @cond_var.Cond
}

///|
/// A file that's as large as this is sent at once.
const LARGE = 4_000_000L

///|
/// The most that's kept on this machine's disk while the cloud can't be reached. Events need the disk more.
const ROOM = 500_000_000L

///|
async fn Kept::new(
  cloud : @cloud.Cloud,
  host : String,
  volume : String,
) -> Kept {
  let folder = "\{volume}/logs"
  @fs.mkdir(folder, recursive=true, allow_exist=true, permission=0o700)
  let waiting = []
  // What was written before this started, but for the end of a line perhaps.
  for file in @fs.readdir(folder, sort=true) {
    if file.has_suffix(".jsonl") {
      waiting.push((file, @fs.file_size("\{folder}/\{file}")))
    }
  }
  {
    cloud,
    host,
    folder,
    soon: milliseconds("LOG_AFTER", 60_000),
    late: milliseconds("LATE_AFTER", 900_000),
    retry: milliseconds("RETRY_AFTER", 10_000),
    lines: [],
    file: "",
    since: 0,
    size: 0,
    waiting,
    lost: -1,
    failures: 0,
    next: 0,
    writing: @async.Mutex(),
    ready: Cond(),
    stir: Cond(),
  }
}

///|
/// Writes what there is to the disk.
async fn Kept::write(self : Kept) -> Unit {
  self.writing.acquire()
  defer self.writing.release()
  guard !self.lines.is_empty() else { return }
  let lines = self.lines.copy()
  self.lines.clear()
  let room = self.waiting.iter().fold(init=self.size, (all, f) => all + f.1) <
    ROOM
  if !room {
    self.no_room(lines, "the cloud hasn't had it for too long")
    return
  }
  if self.file == "" {
    self.since = clock()
    self.size = 0
    self.file = "\{self.since}-\{new_key()}.jsonl"
  }
  let bytes = @utf8.encode(lines.join("\n") + "\n")
  // (Told to stop, this still ends what it's writing.)
  @async.protect_from_cancel(() => {
    @fs.write_file(
      "\{self.folder}/\{self.file}",
      bytes,
      append=true,
      create_mode=OpenOrCreate,
      permission=0o600,
    )
  }) catch {
    e if @async.is_being_cancelled() => raise e
    e => {
      self.no_room(lines, e.to_string())
      return
    }
  }
  self.size += bytes.length().to_int64()
  if self.lost >= 0 {
    let lost = self.lost
    self.lost = -1
    note("WARN", "\{lost} lines aren't in the log that's kept")
  }
}

///|
/// Says once that it fails, and only where it's printed: a line about each line would never end.
fn Kept::no_room(self : Kept, lines : Array[String], why : String) -> Unit {
  if self.lost < 0 {
    self.lost = 0
    log.write(
      {
        "severity": "ERROR",
        "message": Json::string("the log isn't kept for now: \{why}"),
        "source": "moon-river",
      },
      kept=false,
    )
  }
  self.lost += lines.length()
}

///|
/// Begins another file, so that this one can be sent.
async fn Kept::turn(self : Kept) -> Unit {
  self.writing.acquire()
  defer self.writing.release()
  if self.file != "" {
    self.waiting.push((self.file, self.size))
    self.file = ""
    self.size = 0
  }
}

///|
/// Writes lines as they come, for as long as the program runs.
async fn Kept::run(self : Kept) -> Unit {
  for ;; {
    while self.lines.is_empty() {
      self.ready.wait()
    }
    self.write()
    self.stir.signal()
  }
}

///|
/// Sends files when it's time, for as long as the program runs.
async fn Kept::send_all(self : Kept) -> Unit {
  for ;; {
    let now = clock()
    if self.file != "" && (self.since + self.soon <= now || self.size >= LARGE) {
      self.turn()
    }
    if !self.waiting.is_empty() && self.next <= now {
      self.step()
      continue
    }
    let mut soonest = now + PATIENCE
    if self.file != "" {
      soonest = @cmp.minimum(soonest, self.since + self.soon)
    }
    if !self.waiting.is_empty() {
      soonest = @cmp.minimum(soonest, self.next)
    }
    @async.with_timeout(@cmp.maximum(soonest - now, 1).to_int(), () => {
      self.stir.wait()
    }) catch {
      e if @async.is_being_cancelled() => raise e
      _ => ()
    }
  }
}

///|
/// Sends the oldest file. If that fails it's tried again, later each time.
async fn Kept::step(self : Kept) -> Unit {
  try {
    self.send(self.waiting[0].0)
    ignore(self.waiting.remove(0))
    self.failures = 0
    self.next = 0
  } catch {
    e if @async.is_being_cancelled() => raise e
    e => {
      self.failures += 1
      self.next = clock() +
        @cmp.minimum(self.retry << @cmp.minimum(self.failures - 1, 5), PATIENCE)
      note(
        "ERROR",
        "the log isn't in the cloud yet, try \{self.failures}: \{e}",
      )
    }
  }
}

///|
/// Has what's written to it.
priv struct Whole {
  bytes : Buffer
}

///|
impl @io.Writer for Whole with fn write_once(self, buf, offset~, len~) {
  self.bytes.write_bytesview(buf[offset:offset + len])
  len
}

///|
/// Where a file goes, by when it was begun: logs/a/2027-01-30/153000123-KEY.jsonl.gz.
fn Kept::key(self : Kept, file : String) -> String {
  let (at, rest) = @web.cut(file, "-")
  let at = stamp(@web.cast_int(at).unwrap_or(0))
  let time = at[11:23]
    .to_owned()
    .replace_all(old=":", new="")
    .replace(old=".", new="")
  "logs/\{self.host}/\{at[:10]}/\{time}-\{rest.unwrap_or("")}.gz"
}

///|
async fn Kept::send(self : Kept, file : String) -> Unit {
  let path = "\{self.folder}/\{file}"
  let key = self.key(file)
  let address = (meth : String) => {
    self.cloud.address(
      meth,
      key,
      now=(@env.now() / 1000UL).reinterpret_as_int64(),
      lasting=300,
    )
  }
  let out = Whole::{ bytes: Buffer(), }
  let gzip = @gzip.Encoder(out)
  gzip.write(@fs.read_file(path).binary())
  gzip.end()
  let bytes = out.bytes.to_bytes()
  let code = @async.with_timeout(60_000, () => {
    put(address("PUT"), bytes, { "If-None-Match": "*" }).code
  }) catch {
    e if @async.is_being_cancelled() => raise e
    // It may be there: the answer was lost, or the cloud hung up as the name's taken.
    e => {
      let there = @async.with_timeout(20_000, () => {
        let (response, client) = @http.get_stream(
          address("GET"),
          headers=strictly({ "Range": "bytes=0-0" }),
        )
        client.close()
        response.code
      })
      if there is (200 | 206) {
        412
      } else {
        raise e
      }
    }
  }
  // The name has a key in it that nobody else has, so one that's there already is this one.
  if !(code is (200 | 412)) {
    fail("the cloud answered \{code}")
  }
  @fs.remove(path)
}

///|
/// Sends what's left when this is told to stop. What can't be is on the disk, for when it starts again.
async fn Kept::stop(self : Kept) -> Unit {
  self.write()
  self.turn()
  @async.with_timeout(4_000, () => {
    while !self.waiting.is_empty() {
      self.send(self.waiting[0].0)
      ignore(self.waiting.remove(0))
    }
  }) catch {
    e => note("WARN", "the end of the log stays on this disk for now: \{e}")
  }
}

///|
/// For how long there has been something that isn't in the cloud, in milliseconds.
fn Kept::oldest(self : Kept) -> Int64 {
  let since = match self.waiting {
    [(file, _), ..] => @web.cast_int(@web.cut(file, "-").0).unwrap_or(0)
    [] if self.file != "" => self.since
    [] => return 0
  }
  @cmp.maximum(clock() - since, 0)
}

///|
/// Adds how the log is to what a program says of itself.
fn Log::health(self : Log, health : Map[String, Json]) -> Unit {
  guard self.kept is Some(kept) else { return }
  let oldest = kept.oldest()
  health["log"] = Json::number((oldest / 1000).to_double())
  if oldest > kept.soon + kept.late {
    health["ok"] = false
  }
}

///|
/// Everything that goes on beside answering, for the log.
fn Log::start(self : Log, group : @async.TaskGroup[Unit]) -> Unit {
  group.spawn_bg(no_wait=true, () => self.run())
  if self.kept is Some(kept) {
    group.spawn_bg(no_wait=true, () => kept.run())
    group.spawn_bg(no_wait=true, () => kept.send_all())
  }
}
