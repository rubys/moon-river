///|
/// One heat, or one dance of it, as a judge scores it or the emcee announces it.
priv struct HeatPage {
  judge : @rows.Person
  present : Bool
  event : @rows.Event
  /// The first couple entered: the page goes by this one's dance.
  first : Couple
  number : Double
  /// "Closed Waltz"
  title : String
  slot : Int64?
  /// As the address has it, for the links to other heats.
  asked : String?
  style : String
  /// How the heat is scored: `1`, `G`, `#`, `+`, `&`, `@`, or `S` for a solo.
  scoring : String
  /// The marks to choose from, if there are any; the last is none.
  columns : Array[String]
  rows : Array[Scored]
  /// By ballroom, for the table.
  floors : Floors[Scored]
  ranking : Final?
  ballrooms : Int64
  /// How many couples to call back, in a semi-final.
  callbacks : Int32?
  /// "Dance 2 of 3: Tango"
  dance : String?
  /// Whether couples are shared out among the judges.
  assigned : Bool
  show : String
  by_level : Bool
  /// With the judge's own couples among the others: every couple's back number, and its color.
  backs : Array[(Int64, Int64?, String)]?
  comments : Map[Int64, String?]
  feedbacks : Array[@rows.Feedback]
  /// And what kind of file it is, if there is one.
  song : (@rows.Song, String?)?
  previous : String?
  next : String?
}

///|
/// A couple to score, or one student when a judge scores a whole category at once.
priv struct Scored {
  couple : Couple
  student : @rows.Person?
  mark : Mark
  /// Whether it's this judge's to score.
  mine : Bool
}

///|
/// What a judge gave.
priv struct Mark {
  value : String
  overall : String
  good : String
  bad : String
}

///|
fn Scored::id(self : Scored) -> String {
  match self.student {
    Some(student) => "heat_\{self.couple.heat.id}_student_\{student.id}"
    None => "heat_\{self.couple.heat.id}"
  }
}

///|
fn HeatPage::emcee(self : HeatPage) -> Bool {
  self.style == "emcee"
}

///|
fn HeatPage::is_solo(self : HeatPage) -> Bool {
  self.first.heat.category == Some("Solo")
}

///|
/// Whether open and closed heats are danced together, and so told apart in the list.
fn HeatPage::combined(self : HeatPage) -> Bool {
  self.event.heat_range_cat == Some(1)
}

///|
/// Whether the emcee can say that this heat is starting: it isn't the current one already.
fn HeatPage::can_start(self : HeatPage) -> Bool {
  self.asked == Some("emcee") &&
  self.event.current_heat.map(n => n.to_double()) != Some(self.number)
}

///|
/// `Event#scoring_for`.
fn scoring_for(event : @rows.Event, category : String) -> String {
  match category {
    "Solo" => event.solo_scoring
    "Multi" => event.multi_scoring
    "Closed" if event.closed_scoring != "=" &&
      event.heat_range_cat.unwrap_or(0) <= 0 => event.closed_scoring
    _ => event.open_scoring
  }
}

///|
/// The marks to choose from in a way of scoring.
fn marks(scoring : String) -> Array[String] {
  match scoring {
    "G" => ["GH", "G", "S", "B", ""]
    "#" | "+" | "&" | "@" => []
    _ => ["1", "2", "3", "F", ""]
  }
}

///|
/// The dance whose settings hold for a multi-dance: the one it's part of, or itself.
fn Agenda::whole(
  self : Agenda,
  multis : Array[@rows.Multi],
  dance : Int64,
) -> @rows.Dance? {
  let whole = multis.iter().find_first(m => m.dance_id == dance)
  match whole.bind(m => self.dances.get(m.parent_id)) {
    Some(whole) => Some(whole)
    None => self.dances.get(dance)
  }
}

///|
/// Whether it has semi-finals.
fn Agenda::has_finals(
  self : Agenda,
  multis : Array[@rows.Multi],
  dance : Int64,
) -> Bool {
  let semi_finals = id => self.dances.get(id) is Some({ semi_finals: true, .. })
  semi_finals(dance) ||
  multis.any(m => m.dance_id == dance && semi_finals(m.parent_id))
}

///|
fn Site::heat(
  self : Site,
  page : Page,
  id : Int64,
  number : Double,
  slot : Int64?,
  asked : String?,
  solos : String?,
) -> Answer raise {
  let judge : @rows.Person = find(self.db, id)
  let event = self.event()
  let (all, _) = couples(self.db, "number = ?", [Real(number)])
  guard all is [first, ..] else {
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
  let judges = self.db.count(
    "SELECT count(*) FROM people WHERE type = 'Judge'",
    [],
  )
  let style = match asked {
    Some(style) if !@web.is_blank(style) => style
    _ => "radio"
  }
  let category = first.heat.category.unwrap_or("")
  let multi = category == "Multi"
  let slot = if multi && slot is None { Some(1L) } else { slot }
  let length = if multi {
    agenda.whole(multis, first.heat.dance_id).bind(d => d.heat_length)
  } else {
    None
  }
  // Each dance's couples are their own competition, if they all dance it in this heat.
  let largest = all.map(c => {
    all.filter(o => o.heat.dance_id == c.heat.dance_id).length()
  })
  let largest = largest.iter().maximum().unwrap_or(0)
  let has_finals = agenda.has_finals(multis, first.heat.dance_id)
  let competes = multi && has_finals && self.dances_whole(number)
  let ranking = if competes &&
    (slot.unwrap_or(0) > length.unwrap_or(0) || largest <= FINALISTS) {
    let open = () => self.final_of(id, number, all, slot, length, agenda)
    Some(if self.read_only { open() } else { self.db.transaction(open) })
  } else {
    None
  }
  let whole_category = if event.student_judge_assignments && ranking is None {
    agenda
    .place(first.placed())
    .bind(p => agenda.categories.get(p.category))
    .filter(c => c.use_category_scoring)
  } else {
    None
  }
  let share = event.assign_judges > 0 && judges > 1
  let assigned = share && style != "emcee" && category != "Solo"
  let show = if share { settings.show_assignments } else { "mixed" }
  let by_level = ranking is None && settings.sort == Some("level")
  let scores : Array[@rows.Score] = @rows.select(
    self.db,
    "WHERE judge_id = ? AND heat_id IN (SELECT id FROM heats WHERE number = ?) ORDER BY id",
    [Integer(id), Real(number)],
  )
  let judged = (c : Couple) => scores.any(s => s.heat_id == Some(c.heat.id))
  let rows = match whole_category {
    Some(c) => self.students(id, c.id, all, assigned~)
    None =>
      all.map(c => {
        let mark = scores.filter(s => {
          s.heat_id == Some(c.heat.id) && s.slot == slot
        })
        {
          couple: c,
          student: None,
          mark: mark_of(mark, s => s.value),
          mine: !assigned || judged(c),
        }
      })
  }
  let order = (a : Scored, b : Scored, keys : (Couple) -> Array[Int64]) => {
    let own = (r : Scored) => {
      if show != "mixed" && judged(r.couple) {
        0L
      } else {
        1L
      }
    }
    let (a, b) = ([own(a), ..keys(a.couple)], [own(b), ..keys(b.couple)])
    a
    .iter()
    .zip(b.iter())
    .map(k => k.0.compare(k.1))
    .find_first(o => o != 0)
    .unwrap_or(0)
  }
  // Cards stay in the order couples were entered.
  let entered = rows.copy()
  rows.stable_sort_by((a, b) => {
    order(a, b, c => [c.heat.dance_id, c.lead.back.unwrap_or(0)])
  })
  let table = ranking is None && category != "Solo" && style != "cards"
  let scoring = if category == "Solo" {
    "S"
  } else {
    scoring_for(event, category)
  }
  let combined = event.heat_range_cat == Some(1)
  let columns = if ranking is Some({ couples: [], .. }) {
    []
  } else if combined &&
    category is ("Open" | "Closed") &&
    (category == "Open" || event.closed_scoring == "=") {
    marks(event.closed_scoring)
  } else {
    marks(scoring_for(event, category))
  }
  let floors = if table || columns.is_empty() {
    self.floors_of(event, agenda, number, rows, whole=whole_category is Some(_))
  } else {
    []
  }
  if by_level {
    for floor in floors {
      floor.1.stable_sort_by((a, b) => {
        order(a, b, c => {
          [c.entry.level_id, c.entry.age_id, c.lead.back.unwrap_or(0)]
        })
      })
    }
  }
  let shown = match ranking {
    Some(ranking) => ranking.couples
    None => all
  }
  let comments : Map[Int64, String?] = Map([])
  for s in scores {
    if s.heat_id is Some(heat) {
      comments[heat] = s.comments
    }
  }
  let (previous, next) = self.neighbors(
    agenda,
    multis,
    number,
    downcase(solos.unwrap_or(settings.review_solos)),
  )
  let to = (n, slot) => self.heat_path(id, n, slot, asked)
  // The dances of a heat with finals are danced twice, unless everyone was in the final at once.
  let last = match length {
    Some(n) if has_finals && (ranking is None || slot.unwrap_or(0) > n) => n * 2
    Some(n) => n
    None => 0
  }
  let at = slot.unwrap_or(0)
  let next = if at < last {
    Some(to(number, Some(at + 1)))
  } else {
    next.map(n => to(n.number, n.dances.map(_ => 1L)))
  }
  let previous = if last > 0 && at > 1 {
    Some(to(number, Some(at - 1)))
  } else {
    previous.map(n => to(n.number, n.dances))
  }
  let solos = if category == "Solo" {
    self.acts(event, agenda, all, rows)
  } else {
    []
  }
  let combo = if solos.length() == 1 { first.combo(agenda) } else { "" }
  let ballrooms = self.ballrooms_in(
    event,
    agenda,
    rows.get(0).map(r => r.couple).unwrap_or(first),
    whole=whole_category is Some(_),
  )
  let heat : HeatPage = {
    ballrooms,
    judge,
    present: settings.id == 0 || settings.present,
    event,
    first,
    number,
    title: "\{heat_title(shown, agenda, combined~)}\{combo}",
    slot,
    asked,
    style,
    scoring,
    columns,
    rows: if table {
      rows
    } else {
      entered
    },
    floors,
    ranking,
    callbacks: if competes && ranking is None {
      Some(6)
    } else {
      None
    },
    dance: self.dance_now(
      agenda,
      multis,
      first.heat.dance_id,
      slot,
      ranking is Some(_),
    ),
    assigned,
    show,
    by_level,
    backs: if event.assign_judges != 0 && show == "mixed" && style != "emcee" {
      Some(self.backs(event, all, scores))
    } else {
      None
    },
    comments,
    feedbacks: @rows.select(self.db, "ORDER BY id", []),
    song: if style == "emcee" {
      self.song(first.heat.dance_id, number)
    } else {
      None
    },
    previous,
    next,
  }
  let body = heat_page(self, page, heat, solos)
  let answer = { ..page, body, bare: true, main: "mx-0 px-5", }.answer(self)
  if ranking is Some({ scored: true, .. }) {
    { ..answer, broadcasts: [self.score_update()], }
  } else {
    answer
  }
}

///|
/// Whether everyone who dances the dances of this heat does it in this heat.
fn Site::dances_whole(self : Site, number : Double) -> Bool raise {
  self.db.count(
    "SELECT count(*) FROM heats WHERE number > 0 AND number <> ?1 AND dance_id IN (SELECT dance_id FROM heats WHERE number = ?1)",
    [Real(number)],
  ) ==
  0
}

///|
/// What the scores for one couple come to. There may be more than one, if two were saved at once.
fn mark_of(
  given : Array[@rows.Score],
  value : (@rows.Score) -> String?,
) -> Mark {
  let of = field => given.last().bind(field).unwrap_or("")
  {
    value: given.filter_map(value).last().unwrap_or(""),
    overall: of(s => s.value),
    good: of(s => s.good),
    bad: of(s => s.bad),
  }
}

///|
/// A row for each student, when judges score them for a whole category. Those scores are kept under
/// the category's number, negative, and hold the mark in `good`.
fn Site::students(
  self : Site,
  judge : Int64,
  category : Int64,
  all : Array[Couple],
  assigned~ : Bool,
) -> Array[Scored] raise {
  let scores : Array[@rows.Score] = @rows.select(
    self.db,
    "WHERE judge_id = ? AND heat_id = ? ORDER BY id",
    [Integer(judge), Integer(-category)],
  )
  let rows = []
  for c in all {
    for student in [c.lead, c.follow] {
      if !is_student(student) {
        continue
      }
      let given = scores.filter(s => s.person_id == Some(student.id))
      rows.push({
        couple: c,
        student: Some(student),
        mark: mark_of(given, s => s.good),
        mine: !assigned || !given.is_empty(),
      })
    }
  }
  rows
}

///|
/// Who dances in which ballroom.
fn Site::floors_of(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  number : Double,
  rows : Array[Scored],
  whole~ : Bool,
) -> Floors[Scored] raise {
  guard rows is [first, ..] else { return [] }
  // Where judges score whole categories, showcase goes by the event's setting and nothing else.
  let setting = self.ballrooms_in(event, agenda, first.couple, whole~)
  let stored = (r : Scored) => if whole { None } else { r.couple.heat.ballroom }
  if rotating(setting) is None ||
    !rows.any(r => stored(r).map(@web.is_blank).unwrap_or(true)) {
    return floors(setting, rows, r => r.couple, stored)
  }
  let floors = self
    .rotated(event, agenda, number)
    .map(floor => {
      (
        floor.0,
        floor.1
        .iter()
        .flat_map(c => rows.iter().filter(r => r.couple.heat.id == c.heat.id))
        .to_array(),
      )
    })
  floors
}

///|
fn Site::ballrooms_in(
  _ : Site,
  event : @rows.Event,
  agenda : Agenda,
  couple : Couple,
  whole~ : Bool,
) -> Int64 {
  if whole {
    return event.ballrooms
  }
  agenda
  .place(couple.placed())
  .bind(p => agenda.categories.get(p.category))
  .bind(c => c.ballrooms)
  .unwrap_or(event.ballrooms)
}

///|
/// "Closed Waltz"; with several dances at once, "Multi" and their category.
fn heat_title(
  shown : Array[Couple],
  agenda : Agenda,
  combined~ : Bool,
) -> String {
  guard shown is [first, ..] else { return "-" }
  let name = if shown.all(c => c.heat.dance_id == first.heat.dance_id) {
    agenda.dances.get(first.heat.dance_id).map(d => d.name)
  } else {
    // A dance may be in no category.
    match shown.iter().find_first(c => agenda.place(c.placed()) is Some(_)) {
      Some(c) => agenda.place(c.placed()).map(p => p.name)
      None => agenda.dances.get(first.heat.dance_id).map(d => d.name)
    }
  }
  let name = name.unwrap_or("")
  match first.heat.category.unwrap_or("") {
    "Open" | "Closed" if combined => name
    category => "\{category} \{name}"
  }
}

///|
/// A heat to go to. `dances`: how many it has, if it has several.
priv struct Neighbor {
  number : Double
  dances : Int64?
}

///|
/// The heats before and after this one, passing over solos that the judge doesn't score.
fn Site::neighbors(
  self : Site,
  agenda : Agenda,
  multis : Array[@rows.Multi],
  number : Double,
  solos : String,
) -> (Neighbor?, Neighbor?) raise {
  let list = listed_heats(self.db, false)
    .map(h => h.heat)
    .filter(h => {
      h.number == number || h.category != "Solo" || reviews(solos, h.number)
    })
  let to = (h : Placed) => {
    let length = if h.category == "Multi" {
      agenda.whole(multis, h.dance).bind(d => d.heat_length)
    } else {
      None
    }
    let dances = match length {
      Some(n) if agenda.has_finals(multis, h.dance) &&
        self.db.count("SELECT count(*) FROM heats WHERE number = ?", [
          Real(h.number),
        ]) >
        FINALISTS.to_int64() => Some(n * 2)
      length => length
    }
    { number: h.number, dances, }
  }
  let before = list.filter(h => h.number < number).last()
  let after = list.iter().find_first(h => h.number > number)
  (
    match before {
      Some(h) => Some(to(h))
      None => None
    },
    match after {
      Some(h) => Some(to(h))
      None => None
    },
  )
}

///|
/// Which dance of a multi-dance this is.
fn Site::dance_now(
  _ : Site,
  agenda : Agenda,
  multis : Array[@rows.Multi],
  id : Int64,
  slot : Int64?,
  ranking : Bool,
  recording~ : Bool = false,
) -> String? {
  guard agenda.dances.get(id) is Some(dance) &&
    dance.heat_length is Some(length) else {
    return None
  }
  let at = slot.unwrap_or(0)
  let (round, at) = if !dance.semi_finals {
    ("Dance", at)
  } else if !ranking {
    ("Semi-final", at)
  } else {
    ("Final", if at > length { at - length } else { at })
  }
  let at = if slot is None { "" } else { at.to_string() }
  let place = "\{round} \{at} of \{length}:"
  guard slot is Some(slot) else { return Some(place) }
  let name = agenda
    .dances_in(multis, id, length, slot, final=recording && ranking)
    .unwrap_or("DJ's choice")
  Some("\{place} \{name}")
}

///|
/// What's danced in one of a multi-dance's slots, if that's been said.
fn Agenda::dances_in(
  self : Agenda,
  multis : Array[@rows.Multi],
  id : Int64,
  length : Int64,
  slot : Int64,
  final~ : Bool = false,
) -> String? {
  let parts : Map[Int64?, Array[@rows.Dance]] = Map([])
  for m in multis {
    if m.parent_id == id && self.dances.get(m.dance_id) is Some(d) {
      parts.get_or_init(m.slot, () => []).push(d)
    }
  }
  for _, list in parts {
    list.stable_sort_by((a, b) => {
      a.order.unwrap_or(0).compare(b.order.unwrap_or(0))
    })
  }
  let names = (list : Array[@rows.Dance]) => list.map(d => d.name).join(" / ")
  // A final has the dances of its semi-final.
  let here = match parts.get(Some(slot)) {
    None if final && length > 0 => parts.get(Some((slot - 1) % length + 1))
    here => here
  }
  match (here, parts.values().last()) {
    (Some(here), _) if parts.length() > 1 => Some(names(here))
    (_, Some(last)) if last.length().to_int64() == length =>
      Some(last[((slot - 1 + length) % length).to_int()].name)
    (_, Some(last)) => Some(names(last))
    (_, None) => None
  }
}

///|
/// The back numbers of a heat for a judge who sees their own couples among the others: red if no
/// judge has them, gray if they were scored before the event.
fn Site::backs(
  self : Site,
  event : @rows.Event,
  all : Array[Couple],
  scores : Array[@rows.Score],
) -> Array[(Int64, Int64?, String)] raise {
  let ids = (having : String, args : Array[@db.Value]) => {
    self.db
    .query(
      "SELECT h.id FROM heats h WHERE h.number = ? AND \{having}",
      [@db.Real(all[0].number()), ..args],
    )
    .filter_map(r => r[0].int())
  }
  let nobody = ids(
    "NOT EXISTS (SELECT 1 FROM scores s WHERE s.heat_id = h.id)",
    [],
  )
  let early = match event.date.bind(first_day) {
    Some(date) =>
      ids(
        "EXISTS (SELECT 1 FROM scores s WHERE s.heat_id = h.id AND s.updated_at < ?)",
        [Text(date)],
      )
    None => []
  }
  // The judge's own first where numbers are the same, as they were given to them.
  let order : Map[Int64, Unit] = Map([])
  for id in [..scores.filter_map(s => s.heat_id), ..early, ..nobody] {
    order[id] = ()
  }
  let list = order
    .keys()
    .filter_map(id => all.iter().find_first(c => c.heat.id == id))
    .to_array()
  let last = 1_000_000_000L
  list.stable_sort_by((a, b) => {
    a.lead.back.unwrap_or(last).compare(b.lead.back.unwrap_or(last))
  })
  list.map(c => {
    let color = if nobody.contains(c.heat.id) {
      "text-red-400"
    } else if early.contains(c.heat.id) {
      "text-gray-400"
    } else {
      "text-black"
    }
    (c.heat.id, c.lead.back, color)
  })
}

///|
/// The song for a heat: a dance's songs take turns.
fn Site::song(
  self : Site,
  dance : Int64,
  number : Double,
) -> (@rows.Song, String?)? raise {
  let songs : Array[@rows.Song] = @rows.select(
    self.db,
    "WHERE dance_id = ? ORDER BY \"order\", id",
    [Integer(dance)],
  )
  if songs.is_empty() {
    return None
  }
  let before = self.db.count(
    "SELECT count(DISTINCT number) FROM heats WHERE dance_id = ? AND number < ?",
    [Integer(dance), Real(number)],
  )
  let song = songs[before.to_int() % songs.length()]
  Some((song, self.file_of("Song", song.id).bind(f => f.content_type)))
}

///|
/// What's wrong with the event's own feedback buttons.
fn feedback_errors(feedbacks : Array[@rows.Feedback]) -> Array[String] {
  let errors = []
  let seen : Map[String, String] = Map([])
  for f in feedbacks {
    let value = f.value.unwrap_or("")
    let abbr = f.abbr.unwrap_or("")
    if @web.is_blank(abbr) {
      errors.push("Feedback \"\{value}\" has an empty abbreviation")
    } else if seen.get(abbr) is Some(other) {
      errors.push(
        "Duplicate abbreviation \"\{abbr}\" used by both \"\{other}\" and \"\{value}\"",
      )
    } else {
      seen[abbr] = value
    }
  }
  errors
}

///|
/// A button for something a couple did well or could do better.
type Skill = (String, String)

///|
const ZERO_WIDTH_SPACE = "\u{200b}"

///|
fn usual_skills(scoring : String) -> Array[Skill] {
  let lead = ("LF", "Lead/\{ZERO_WIDTH_SPACE}Follow")
  if scoring == "+" {
    [
      ("DF", "Dance Frame"),
      ("T", "Timing"),
      lead,
      ("CM", "Cuban Motion"),
      ("RF", "Rise & Fall"),
      ("FW", "Footwork"),
      ("B", "Balance"),
      ("AS", "Arm Styling"),
      ("CB", "Contra-Body"),
      ("FC", "Floor Craft"),
    ]
  } else {
    [
      ("F", "Frame"),
      ("P", "Posture"),
      ("FW", "Footwork"),
      lead,
      ("T", "Timing"),
      ("S", "Styling"),
    ]
  }
}

///|
/// The event's own feedback buttons by their place, which may leave gaps.
fn own_skills(feedbacks : Array[@rows.Feedback]) -> Array[Skill?] {
  let last = feedbacks.iter().filter_map(f => f.order).maximum().unwrap_or(0)
  Array::makei(last.to_int(), i => {
    feedbacks
    .iter()
    .find_first(f => f.order == Some(i.to_int64() + 1))
    .map(f => (f.abbr.unwrap_or(""), f.value.unwrap_or("")))
  })
}

///|
/// The overall scores a couple can get along with feedback.
fn overall_marks(scoring : String) -> Array[String] {
  match scoring {
    "&" => ["1", "2", "3", "4", "5"]
    "@" => ["B", "S", "G", "GH"]
    _ => []
  }
}

///|
/// A solo in a heat. There's usually one, but several can have the same number.
priv struct Act {
  couple : Couple
  /// What it's danced to: "Cha Cha / Hip Hop"
  dance : String
  names : String
  studio : String
  /// The judge's score.
  given : String
}

///|
fn Site::acts(
  self : Site,
  event : @rows.Event,
  agenda : Agenda,
  all : Array[Couple],
  rows : Array[Scored],
) -> Array[Act] raise {
  let list = all.copy()
  let key = (c : Couple) => (c.heat.dance_id, c.lead.back.unwrap_or(0))
  list.stable_sort_by((a, b) => key(a).compare(key(b)))
  list.map(c => {
    let (names, studio) = self.performers(event, c)
    let given = rows
      .filter(r => r.couple.heat.id == c.heat.id && r.mark.value != "")
      .last()
    let dance = agenda.dances.get(c.heat.dance_id).map(d => d.name)
    {
      couple: c,
      dance: "\{dance.unwrap_or("")}\{c.combo(agenda)}",
      names,
      studio,
      given: given.map(r => r.mark.value).unwrap_or(""),
    }
  })
}

///|
/// " / Hip Hop", for a solo to two dances.
fn Couple::combo(self : Couple, agenda : Agenda) -> String {
  match
    self.solo.bind(s => s.combo_dance_id).bind(id => agenda.dances.get(id)) {
    Some(dance) => " / \{dance.name}"
    None => ""
  }
}

///|
/// Who a solo is by, and their studio.
fn Site::performers(
  self : Site,
  event : @rows.Event,
  c : Couple,
) -> (String, String) raise {
  let list = if c.lead.id == 0 {
    []
  } else if event.column_order == 1 || is_professional(c.follow) {
    [c.lead, c.follow]
  } else {
    [c.follow, c.lead]
  }
  for m in c.formation {
    if m.0.on_floor {
      list.push(m.1)
    }
  }
  let studio_id = match list {
    [first, ..] => first.studio_id
    [] =>
      match c.entry.instructor_id {
        Some(id) => {
          let instructor : @rows.Person = find(self.db, id)
          instructor.studio_id
        }
        None => None
      }
  }
  let studio = match studio_id {
    Some(id) => {
      let studio : @rows.Studio = find(self.db, id)
      studio.name
    }
    None => ""
  }
  let names = match list {
    [] => ""
    [a, b] => {
      let last = (p : @rows.Person) => names_of(p.name).get(0)
      let first = if last(a) == last(b) {
        names_of(a.name).last().unwrap_or("")
      } else {
        display_name(a.name)
      }
      "\{first} and \{display_name(b.name)}"
    }
    [.. most, last] =>
      [..most.map(p => display_name(p.name)), "and \{display_name(last.name)}"].join(
        ", ",
      )
  }
  (names, studio)
}

///|
/// The four parts of a solo's score: Technique, Execution, Presentation and Showmanship.
fn solo_parts(value : String) -> Array[(String, String, String)] {
  let parts = if value.has_prefix("{") {
    Some(@json.parse(value)) catch {
      _ => None
    }
  } else {
    None
  }
  [
    ("Technique", "technique"),
    ("Execution", "execution"),
    ("Presentation", "poise"),
    ("Showmanship", "showmanship"),
  ].map(p => {
    let given = match parts {
      Some(Object(o)) =>
        match o.get(p.1) {
          Some(String(s)) => s
          Some(Number(n, ..)) => number_text(n)
          _ => ""
        }
      _ => ""
    }
    (p.0, p.1, given)
  })
}

///|
/// Whether to say which ballroom each couple is in.
fn HeatPage::rooms_shown(self : HeatPage) -> Bool {
  self.ballrooms > 1
}

///|
/// The names of the columns for the two dancers of a final.
fn partners(event : @rows.Event) -> (String, String) {
  if event.column_order == 1 {
    ("Lead", "Follow")
  } else {
    ("Student", "Instructor")
  }
}

///|
/// "Open - " or "Closed - ", where those are danced together.
fn Couple::told_apart(self : Couple, event : @rows.Event) -> String {
  match self.heat.category {
    Some("Open" | "Closed" as category) if event.heat_range_cat == Some(1) =>
      "\{category} - "
    _ => ""
  }
}

///|
fn HeatPage::comment(self : HeatPage, c : Couple) -> String {
  self.comments.get(c.heat.id).unwrap_or(None).unwrap_or("")
}

///|
/// The two dancers in the order their columns are in.
fn Couple::names(self : Couple, event : @rows.Event) -> Array[@rows.Person] {
  if event.column_order == 1 || is_student(self.lead) {
    [self.lead, self.follow]
  } else {
    [self.follow, self.lead]
  }
}

///|
fn Scored::names(self : Scored, event : @rows.Event) -> Array[@rows.Person] {
  match self.student {
    Some(student) if event.column_order != 1 &&
      student.id != self.couple.lead.id =>
      [self.couple.follow, self.couple.lead]
    Some(_) => [self.couple.lead, self.couple.follow]
    None => self.couple.names(event)
  }
}

///|
fn Scored::studio_name(self : Scored) -> String {
  match self.student {
    Some(student) if student.id != self.couple.subject.id =>
      (self.couple.studio_of)(student)
    _ => self.couple.studio.map(s => s.name).unwrap_or("")
  }
}

///|
/// `Entry#level_name`.
fn Couple::level_name(self : Couple) -> String {
  if self.pro() {
    "Professional"
  } else if self.lead.id == 0 {
    "Studio Formation"
  } else {
    self.level.map(l => l.name).unwrap_or("")
  }
}

///|
/// What a solo is danced to, for the emcee.
fn Couple::music(self : Couple) -> Array[(String, String)] {
  [
    ("Song", self.solo.bind(s => s.song)),
    ("Artist", self.solo.bind(s => s.artist)),
  ].filter_map(line => {
    match line.1 {
      Some(text) if !@web.is_blank(text) => Some((line.0, text))
      _ => None
    }
  })
}
