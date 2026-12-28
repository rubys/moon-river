// What judges say about couples, in their own voice, for students to listen to later.

///|
/// A heat, for a judge to record what they have to say about its couples.
priv struct RecordingPage {
  judge : @rows.Person
  number : Double
  /// "Closed Waltz"
  title : String
  /// " / Tango", for a solo to two dances
  combo : String
  /// "Dance 2 of 3: Tango"
  dance : String?
  first : Couple
  couples : Array[Couple]
  recorded : Array[Recorded]
  previous : String?
  next : String?
}

///|
/// What a judge said about a couple. `file`: where it is, if it is.
priv struct Recorded {
  id : Int64
  couple : Couple
  file : String?
}

///|
/// "#12 - Jane Doe & John Smith"
fn Couple::called(self : Couple) -> String {
  let back = match self.lead.back {
    Some(back) => "#\{back} - "
    None => ""
  }
  "\{back}\{display_name(self.lead.name)} & \{display_name(self.follow.name)}"
}

///|
fn Site::recording_heat_path(
  self : Site,
  judge : Int64,
  number : Double,
  slot : Int64?,
) -> String {
  let slot = match slot {
    Some(slot) => "/\{slot}"
    None => ""
  }
  "\{self.root}/recordings/\{judge}/heat/\{number_text(number)}\{slot}"
}

///|
fn Site::recording_path(self : Site, id : Int64) -> String {
  "\{self.root}/recordings/\{id}"
}

///|
fn Site::upload_recording_path(
  self : Site,
  judge : Int64,
  heat : Int64,
) -> String {
  "\{self.root}/recordings/\{judge}/heat/\{heat}/upload"
}

///|
/// Which of them has a file, by the file's key: a new recording has another address, so a browser that
/// kept the old one doesn't play it.
fn Site::recording_file(self : Site, at : String, id : Int64) -> String? raise {
  self
  .file_of("Recording", id, name="audio")
  .map(blob => "\{at}?key=\{blob.key}")
}

///|
fn Site::recording_heat(
  self : Site,
  page : Page,
  id : Int64,
  number : Double,
  slot : Int64?,
) -> Answer raise {
  let judge : @rows.Person = find(self.db, id)
  let event = self.event()
  let (all, _) = couples(self.db, "number = ?", [Real(number)])
  guard all is [entered, ..] else {
    return {
      response: @web.Response::text(
        "Heat \{number_text(number)} not found",
        status=404,
      ),
      broadcasts: [],
    }
  }
  let agenda = agenda(self.db)
  let multis : Array[@rows.Multi] = @rows.select(self.db, "ORDER BY id", [])
  let settings = judge_settings(self.db, id)
  let title = heat_title(all, agenda, combined=event.heat_range_cat == Some(1))
  let recorded = []
  if settings.id != 0 {
    let recordings : Array[@rows.Recording] = @rows.select(
      self.db,
      "WHERE judge_id = ? AND heat_id IN (SELECT id FROM heats WHERE number = ?) ORDER BY id",
      [Integer(settings.id), Real(number)],
    )
    for couple in all {
      if recordings.iter().find_first(r => r.heat_id == couple.heat.id)
        is Some(r) {
        recorded.push({
          id: r.id,
          couple,
          file: self.recording_file("\{self.recording_path(r.id)}/audio", r.id),
        })
      }
    }
  }
  let order = (c : Couple) => {
    let back = c.lead.back.unwrap_or(0)
    if settings.sort == Some("level") {
      (c.entry.level_id, c.entry.age_id, back, c.heat.dance_id)
    } else {
      (c.heat.dance_id, back, 0L, 0L)
    }
  }
  all.stable_sort_by((a, b) => order(a).compare(order(b)))
  let first = all[0]
  let slot = if entered.heat.category == Some("Multi") && slot is None {
    Some(1L)
  } else {
    slot
  }
  let danced = agenda.dances.get(first.heat.dance_id)
  let length = danced.bind(d => d.heat_length)
  let finals = danced.map(d => d.semi_finals).unwrap_or(false)
  let at = slot.unwrap_or(0)
  // With no more than this, there's only a final.
  let few = all.length() <= FINALISTS
  let before = self.neighbors(
    agenda,
    multis,
    number,
    downcase(settings.review_solos),
  )
  let to = (n : Neighbor, slot : (Int64) -> Int64) => {
    self.recording_heat_path(id, n.number, n.dances.map(slot))
  }
  let next = match length {
    Some(n) if at < (if finals && !few { n * 2 } else { n }) =>
      Some(self.recording_heat_path(id, number, Some(at + 1)))
    _ => before.1.map(n => to(n, _ => 1))
  }
  let previous = if length is Some(_) && at > 1 {
    Some(self.recording_heat_path(id, number, Some(at - 1)))
  } else {
    before.0.map(n => to(n, last => last))
  }
  let shown = {
    judge,
    number,
    title,
    combo: first.combo(agenda),
    dance: self.dance_now(
      agenda,
      multis,
      first.heat.dance_id,
      slot,
      finals && (few || at > length.unwrap_or(0)),
      recording=true,
    ),
    first,
    couples: all,
    recorded,
    previous,
    next,
  }
  let body = recording_page(self, page, event, shown)
  { ..page, body, bare: true, main: "mx-0 px-5", }.answer(self)
}

///|
/// Keeps what a judge said about a couple, in place of what they'd said before.
fn Site::upload_recording(
  self : Site,
  person : Int64,
  heat : Int64,
  request : @web.Request,
) -> Answer raise {
  let person : @rows.Person = find(self.db, person)
  let heat : @rows.Heat = find(self.db, heat)
  // "audio/mp4;codecs=opus"
  let kind = @web.cut(request.header("content-type").unwrap_or(""), ";").0
    |> @web.strip
  guard kind.strip_prefix("audio/") is Some(extension) &&
    extension != "" &&
    extension.iter().all(c => c is ('a'..<='z' | '0'..<='9' | '-' | '.' | '+')) else {
    raise Invalid("That isn't a recording.")
  }
  if request.body.length() == 0 {
    raise Invalid("There's nothing in that recording.")
  }
  let judge = self.change_judge(person.id, judge => judge)
  let (id, blob, file) = self.db.transaction(() => {
    let was : @rows.Recording? = @rows.first(
      self.db,
      "WHERE judge_id = ? AND heat_id = ? ORDER BY id",
      [Integer(judge.id), Integer(heat.id)],
    )
    let id = match was {
      Some(was) => was.id
      None => {
        let new : @rows.Recording = @rows.Row::blank()
        @rows.insert(self.db, { ..new, judge_id: judge.id, heat_id: heat.id, })
      }
    }
    let time = self.db.count("SELECT unixepoch()", [])
    let file = self.attach("Recording", id, name="audio", {
      filename: "recording-\{person.id}-\{heat.id}-\{time}.\{extension}",
      content_type: kind,
      data: request.body,
    })
    (id, self.recording_file("\{self.recording_path(id)}/audio", id), file)
  })
  let said : Json = {
    "status": "success",
    "message": "Recording uploaded successfully",
    "url": Json::string(blob.unwrap_or("")),
    "path": Json::string(self.recording_path(id)),
  }
  {
    response: { ..@web.Response::json(said.stringify()), keep: [file], },
    broadcasts: [],
  }
}

///|
/// The sound of a recording. `key`: only if it's still this one.
fn Site::recording_audio(
  self : Site,
  id : Int64,
  key : String?,
) -> Answer raise {
  match self.file_of("Recording", id, name="audio") {
    Some(blob) if key is None || key == Some(blob.key) => self.play(blob)
    _ => raise NotFound
  }
}

///|
fn Site::recording_destroy(
  self : Site,
  id : Int64,
  request : @web.Request,
) -> Answer raise {
  let was : @rows.Recording = find(self.db, id)
  let judge : @rows.Judge = find(self.db, was.judge_id)
  let heat : @rows.Heat = find(self.db, was.heat_id)
  self.db.transaction(() => ignore(destroy(self.db, "recordings", [id])))
  if request.header("accept").unwrap_or("").has_prefix("application/json") {
    return {
      response: { ..@web.Response::text("", status=204), headers: [], },
      broadcasts: [],
    }
  }
  self.redirect(
    self.recording_heat_path(judge.person_id, heat.number.unwrap_or(0), None),
    notice="Recording was successfully destroyed.",
    status=303,
  )
}

///|
/// How long a student's link works: 30 days.
const LINK_LASTS = 2592000L

///|
/// The address of a student's recordings, which nobody can guess from another's: who it's for, when it was
/// made, and a signature. None if there's nothing here to sign with.
fn Site::student_recordings_path(self : Site, student : Int64) -> String? raise {
  guard self.seal is Some(seal) else { return None }
  let time = self.db.count("SELECT unixepoch()", [])
  let signature = seal(self.student_link(student, time))
  Some("\{self.root}/public/recordings/student/\{student}-\{time}-\{signature}")
}

///|
fn Site::student_link(self : Site, student : Int64, time : Int64) -> String {
  "recordings \{self.name} \{student} \{time}"
}

///|
/// Whose recordings a link is to, if it's one that was made here and hasn't run out.
fn Site::student_of(self : Site, token : String) -> Int64? raise {
  guard self.seal is Some(seal) &&
    token.split("-").map(s => s.to_owned()).to_array()
    is [student, time, signature] &&
    @web.cast_int(student) is Some(student) &&
    @web.cast_int(time) is Some(time) else {
    return None
  }
  let now = self.db.count("SELECT unixepoch()", [])
  if signature == seal(self.student_link(student, time)) &&
    now - time <= LINK_LASTS {
    Some(student)
  } else {
    None
  }
}

///|
/// A row of a student's page. `kind`: what kind of sound it is.
priv struct Heard {
  heat : Double
  partner : @rows.Person
  judge : @rows.Person
  file : (String, String)?
}

///|
/// What judges had to say about a student, for anyone who has the link.
fn Site::student_recordings(
  self : Site,
  page : Page,
  token : String,
) -> Answer raise {
  guard self.student_of(token) is Some(id) &&
    @rows.first(self.db, "WHERE id = ?", [Integer(id)]) is Some(student) else {
    return self.redirect("\{self.root}/", notice="Student not found")
  }
  let _ : @rows.Person = student
  let at = "\{self.root}/public/recordings/student/\{token}"
  let heard = []
  for
    r in self.db.query(
      "SELECT r.id, h.number, CASE e.lead_id WHEN ? THEN e.follow_id ELSE e.lead_id END, j.person_id FROM recordings r JOIN heats h ON h.id = r.heat_id JOIN entries e ON e.id = h.entry_id JOIN judges j ON j.id = r.judge_id WHERE ? IN (e.lead_id, e.follow_id) ORDER BY h.number, r.id",
      [Integer(id), Integer(id)],
    ) {
    guard (r[0].int(), r[2].int(), r[3].int())
      is (Some(recording), Some(partner), Some(judge)) else {
      continue
    }
    heard.push({
      heat: r[1].real().unwrap_or(0),
      partner: find(self.db, partner),
      judge: find(self.db, judge),
      file: self
      .file_of("Recording", recording, name="audio")
      .map(blob => {
        (
          "\{at}/\{recording}?key=\{blob.key}",
          blob.content_type.unwrap_or("audio/webm"),
        )
      }),
    })
  }
  let link = "\{page.origin}\{at}"
  guard @qr.encode(link) is Some(code) else {
    raise @web.BadRequest("too long for a QR code")
  }
  page
  .showing(
    student_recordings(page, student, heard, link, @web.Html::raw(code.svg())),
  )
  .answer(self)
}

///|
/// One of a student's recordings, and nobody else's.
fn Site::student_audio(
  self : Site,
  token : String,
  id : Int64,
  key : String?,
) -> Answer raise {
  guard self.student_of(token) is Some(student) &&
    self.db.count(
      "SELECT count(*) FROM recordings r JOIN heats h ON h.id = r.heat_id JOIN entries e ON e.id = h.entry_id WHERE r.id = ? AND ? IN (e.lead_id, e.follow_id)",
      [Integer(id), Integer(student)],
    ) >
    0 else {
    raise NotFound
  }
  self.recording_audio(id, key)
}
