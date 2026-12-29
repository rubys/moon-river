// Score sheets: what the judges said of each student.

///|
/// How a couple did in a competition with a final: their place in each dance, and overall.
priv struct Result {
  dances : Array[(String, Double)]
  place : Int32
}

///|
/// What score sheets are made from.
priv struct ScoreSheets {
  event : @rows.Event
  agenda : Agenda
  /// Who dances in which heats, in order.
  dancing : Map[Int64, Array[Couple]]
  by_dance : Map[Int64, Array[Couple]]
  /// By heat, or by category for those given for one, which have a negative id.
  scores : Map[Int64, Array[@rows.Score]]
  judges : Map[Int64, @rows.Person]
  /// What feedback can be about: each abbreviation, and what it's short for.
  skills : Array[Skill]
  children : Map[Int64, Array[@rows.Multi]]
  /// Worked out when somebody's in it.
  results : Map[Int64, Map[Int64, Result]]
}

///|
/// Whether a judge has said anything. A score may only say who is to judge.
fn given(s : @rows.Score) -> Bool {
  [s.value, s.good, s.bad, s.comments].any(text => !blank(text))
}

///|
/// Everybody on the floor.
fn Couple::on_floor(self : Couple) -> Array[@rows.Person] {
  let list : Array[@rows.Person] = []
  for
    p in [
      self.lead,
      self.follow,
      ..self.formation.filter(f => f.0.on_floor).map(f => f.1),
    ] {
    if p.id != 0 && !list.any(q => q.id == p.id) {
      list.push(p)
    }
  }
  list
}

///|
/// The parts of a score that's given in parts, without those that are still at zero.
fn parts_given(value : String) -> Array[(String, String)] {
  guard value.has_prefix("{") else { return [] }
  let parts = @json.parse(value) catch { _ => Json::null() }
  guard parts is Object(parts) else { return [] }
  parts
  .to_array()
  .filter_map(p => {
    let part = match p.1 {
      String(text) => @web.strip(text)
      Number(n, ..) => number_text(n)
      _ => ""
    }
    if part is ("" | "0") {
      None
    } else {
      Some((p.0, part))
    }
  })
}

///|
fn is_number(text : String) -> Bool {
  text != "" && text.iter().all(c => c is ('0'..<='9'))
}

///|
/// A score as it's shown. One in parts is their total.
fn ScoreSheets::mark(self : ScoreSheets, s : @rows.Score) -> String {
  let value = @web.strip(s.value.unwrap_or(""))
  if value.has_prefix("{") {
    let parts = parts_given(value)
    if parts.is_empty() || !parts.all(p => is_number(p.1)) {
      return ""
    }
    let total = parts.fold(init=0L, (sum, p) => {
      sum + @web.cast_int(p.1).unwrap_or(0)
    })
    total.to_string()
  } else if value == "F" {
    self.event.finalist
  } else {
    value
  }
}

///|
/// Feedback spelled out.
fn ScoreSheets::spelled(
  self : ScoreSheets,
  lists : Array[String?],
) -> Array[Json] {
  let all : Array[String] = []
  for list in lists {
    for abbr in words(list) {
      if !all.contains(abbr) {
        all.push(abbr)
      }
    }
  }
  all.map(abbr => {
    let name = self.skills.iter().filter(s => s.0 == abbr).last()
    Json::string(name.map(s => s.1).unwrap_or(abbr))
  })
}

///|
fn words(text : String?) -> Array[String] {
  text
  .unwrap_or("")
  .split(" ")
  .filter(word => word != "")
  .map(word => word.to_owned())
  .to_array()
}

///|
/// How many slots come before the final's. Eight couples or fewer don't have both.
fn ScoreSheets::semis(self : ScoreSheets, dance : Int64) -> Int64 {
  guard self.agenda.dances.get(dance)
    is Some({ semi_finals: true, heat_length: Some(length), .. }) else {
    return 0
  }
  let entries = Map([])
  for c in self.by_dance.get(dance).unwrap_or([]) {
    entries[c.entry.id] = ()
  }
  if entries.length() > FINALISTS {
    length
  } else {
    0
  }
}

///|
/// A heat. Each judge's feedback has a line of its own; without any, all their scores are on one.
fn ScoreSheets::heat(
  self : ScoreSheets,
  c : Couple,
  person : @rows.Person,
) -> Json {
  let mut scores = self.scores.get(c.heat.id).unwrap_or([]).filter(given)
  // Those who were in the final have their marks from that, and not who called them back.
  let slot = (s : @rows.Score) => s.slot.unwrap_or(0)
  let semis = self.semis(c.heat.dance_id)
  if semis > 0 && scores.any(s => slot(s) > semis) {
    scores = scores.filter(s => slot(s) > semis)
  }
  self.sort_by_judge(scores, slot)
  let judges : Array[Array[@rows.Score]] = []
  for s in scores {
    match judges.last() {
      Some(list) if list[0].judge_id == s.judge_id => list.push(s)
      _ => judges.push([s])
    }
  }
  let kind = c.heat.category.unwrap_or("")
  let counted = scoring_for(self.event, kind) != "+"
  let mut feedback = false
  let lines : Array[Json] = []
  let marks = []
  for list in judges {
    let mark = if counted {
      list.map(s => self.mark(s)).filter(m => !@web.is_blank(m)).join(" ")
    } else {
      ""
    }
    let good = self.spelled(list.map(s => s.good))
    let bad = self.spelled(list.map(s => s.bad))
    if mark != "" {
      marks.push(mark)
    }
    let said = !good.is_empty() || !bad.is_empty()
    feedback = feedback || said
    if said || mark != "" {
      lines.push({
        "score": mark,
        "good": Json::array(good),
        "bad": Json::array(bad),
      })
    }
  }
  let together : Json = { "score": marks.join(" · "), "good": [], "bad": [] }
  let notes = []
  for s in scores {
    let parts = parts_given(@web.strip(s.value.unwrap_or("")))
    if !parts.is_empty() {
      notes.push(parts.map(p => "\{@web.humanize(p.0)}: \{p.1}").join(", "))
    }
    if !blank(s.comments) {
      notes.push(@web.strip(s.comments.unwrap_or("")))
    }
  }
  let others = c.on_floor().filter(p => p.id != person.id)
  others.stable_sort_by((a, b) => a.name.lexical_compare(b.name))
  let n = c.number()
  {
    "number": if n == 0 {
      "–"
    } else {
      number_text(n.abs())
    },
    "dance": self.dance_name(c.heat.dance_id),
    "type": json_text(c.heat.category),
    "who": Json::array(others.map(p => Json::string(display_name(p.name)))),
    "level": c.class_text(self.event),
    "lines": Json::array(if feedback { lines } else { [together] }),
    "notes": Json::array(notes.map(note => Json::string(note))),
  }
}

///|
fn ScoreSheets::judge(self : ScoreSheets, s : @rows.Score) -> String {
  self.judges.get(s.judge_id).map(p => p.name).unwrap_or("")
}

///|
/// By judge, then slot.
fn ScoreSheets::sort_by_judge(
  self : ScoreSheets,
  scores : Array[@rows.Score],
  slot : (@rows.Score) -> Int64,
) -> Unit {
  scores.sort_by((a, b) => {
    let by_name = self.judge(a).lexical_compare(self.judge(b))
    if by_name != 0 {
      return by_name
    }
    (a.judge_id, slot(a), a.id).compare((b.judge_id, slot(b), b.id))
  })
}

///|
fn ScoreSheets::dance_name(self : ScoreSheets, id : Int64) -> String {
  self.agenda.dances.get(id).map(d => d.name).unwrap_or("")
}

///|
/// What each judge says of each skill, when a category is scored as a whole.
fn ScoreSheets::whole_categories(
  self : ScoreSheets,
  person : @rows.Person,
  heats : Array[Couple],
) -> Array[Json] {
  let categories = self.agenda.categories.values().to_array()
  categories.stable_sort_by((a, b) => {
    (a.order.unwrap_or(0), a.id).compare((b.order.unwrap_or(0), b.id))
  })
  let shown : Array[Json] = []
  for category in categories {
    // One of each judge's: the last, should there be more.
    let by_judge = Map([])
    for s in self.scores.get(-category.id).unwrap_or([]) {
      if s.person_id == Some(person.id) && given(s) {
        by_judge[s.judge_id] = s
      }
    }
    if by_judge.is_empty() {
      continue
    }
    let scores = by_judge.values().to_array()
    self.sort_by_judge(scores, _ => 0)
    let dances : Array[String] = []
    for c in heats {
      let name = self.dance_name(c.heat.dance_id)
      if c.number() >= 1 &&
        self.agenda.category(c.placed()) is Some(own) &&
        own.id == category.id &&
        !dances.contains(name) {
        dances.push(name)
      }
    }
    for s in scores {
      let good = words(s.good)
      let bad = words(s.bad)
      let skills = (which : (String) -> Bool) => {
        Json::array(
          self.skills.filter(x => which(x.0)).map(x => Json::string(x.1)),
        )
      }
      let mark = self.mark(s)
      shown.push({
        "name": category.name,
        "judge": display_name(self.judge(s)),
        "dances": Json::array(dances.map(d => Json::string(d))),
        "overall": if @web.is_blank(mark) {
          Json::null()
        } else {
          Json::string(mark)
        },
        "excellent": skills(x => good.contains(x) && !bad.contains(x)),
        "good": skills(x => !good.contains(x) && !bad.contains(x)),
        "needs": skills(x => bad.contains(x)),
        "comments": if blank(s.comments) {
          Json::null()
        } else {
          Json::string(@web.strip(s.comments.unwrap_or("")))
        },
      })
    }
  }
  shown
}

///|
/// One of the dances of a competition: which of its slots, and the marks that each entry has in it.
priv struct JudgedDance {
  slot : Int64
  name : String
  marks : Map[Int64, Array[Int64]]
}

///|
/// What judges made of a competition: of its final, if there's been one.
priv struct Judged {
  judges : Int32
  dances : Array[JudgedDance]
}

///|
fn ScoreSheets::judged(self : ScoreSheets, dance : @rows.Dance) -> Judged {
  let heats = self.by_dance.get(dance.id).unwrap_or([])
  let slots : Array[Int64] = []
  let judges = Map([])
  for c in heats {
    for s in self.scores.get(c.heat.id).unwrap_or([]) {
      judges[s.judge_id] = ()
      if s.slot is Some(slot) && !slots.contains(slot) {
        slots.push(slot)
      }
    }
  }
  slots.sort()
  let semis = self.semis(dance.id)
  let danced = if semis > 0 && slots.any(s => s > semis) {
    slots.filter(s => s > semis)
  } else {
    slots.filter(s => dance.heat_length is None || dance.heat_length >= Some(s))
  }
  let names = Map([])
  for i, child in self.children.get(dance.id).unwrap_or([]) {
    names[danced.get(i).unwrap_or(i.to_int64() + 1)] = self.dance_name(
      child.dance_id,
    )
  }
  let dances = danced.map(slot => {
    let marks : Map[Int64, Array[Int64]] = Map([])
    for c in heats {
      if c.number() <= 0 {
        continue
      }
      for s in self.scores.get(c.heat.id).unwrap_or([]) {
        if s.slot == Some(slot) &&
          s.value is Some(value) &&
          value.lexical_compare("1") >= 0 {
          marks
          .get_or_init(c.entry.id, () => [])
          .push(@web.cast_int(value).unwrap_or(0))
        }
      }
    }
    { slot, name: names.get(slot).unwrap_or("Dance \{slot}"), marks, }
  })
  { judges: judges.length(), dances, }
}

///|
/// Each entry's places in the dances.
fn Judged::results(self : Judged) -> Map[Int64, Map[String, Double]] {
  let results : Map[Int64, Map[String, Double]] = Map([])
  for dance in self.dances {
    for entry, place in places(dance.marks, self.judges / 2 + 1) {
      results.get_or_init(entry, () => Map([]))[dance.name] = place
    }
  }
  results
}

///|
fn Judged::compiling(self : Judged, story? : Story) -> Compiling {
  let marks : Map[Int64, Array[Int64]] = Map([])
  for dance in self.dances {
    for entry, list in dance.marks {
      marks.get_or_init(entry, () => []).append(list)
    }
  }
  {
    places: Map::from_iter(
      self.results().iter().map(x => (x.0, x.1.values().to_array())),
    ),
    marks,
    majority: self.judges * self.dances.length() / 2 + 1,
    story,
  }
}

///|
/// `Dance#scrutineering`: how everybody in a competition's final did, by entry.
fn ScoreSheets::results_of(
  self : ScoreSheets,
  dance : @rows.Dance,
) -> Map[Int64, Result] {
  if self.results.get(dance.id) is Some(known) {
    return known
  }
  let judged = self.judged(dance)
  let results = judged.results()
  let known = Map([])
  for entry, place in judged.compiling().overall() {
    known[entry] = {
      dances: results.get(entry).unwrap_or(Map([])).to_array(),
      place,
    }
  }
  self.results[dance.id] = known
  known
}

///|
fn ScoreSheets::rankings(
  self : ScoreSheets,
  person : @rows.Person,
  heats : Array[Couple],
) -> Array[Json] {
  heats.filter_map(c => {
    guard (c.lead.id == person.id || c.follow.id == person.id) &&
      self.agenda.dances.get(c.heat.dance_id) is Some(dance) &&
      dance.semi_finals &&
      self.results_of(dance).get(c.entry.id) is Some(result) else {
      return None
    }
    let who = c.on_floor().filter(p => p.id != person.id)
    let shown : Json = {
      "number": number_text(c.number().abs()),
      "dance": dance.name,
      "who": Json::array(who.map(p => Json::string(display_name(p.name)))),
      "results": Json::array(
        result.dances.map(d => Json::string("\{d.0}: \{number_text(d.1)}")),
      ),
      "rank": result.place.to_string(),
    }
    Some(shown)
  })
}

///|
fn ScoreSheets::sheet(
  self : ScoreSheets,
  person : @rows.Person,
  studio : String?,
) -> Json? {
  let heats = self.dancing.get(person.id).unwrap_or([])
  let categories = self.whole_categories(person, heats)
  let listed = heats.filter(c => {
    let whole = self.event.student_judge_assignments &&
      self.agenda.category(c.placed())
      is Some({ use_category_scoring: true, .. })
    !whole &&
    (c.number() > 0 || self.scores.get(c.heat.id).unwrap_or([]).any(given))
  })
  if listed.is_empty() && categories.is_empty() {
    return None
  }
  Some({
    "name": person.name,
    "studio": json_text(studio),
    "heats": Json::array(listed.map(c => self.heat(c, person))),
    "categories": Json::array(categories),
    "rankings": Json::array(self.rankings(person, heats)),
  })
}

///|
/// The feedback buttons judges have: the event's own, or else what's usual for how it's scored.
fn Site::skills(self : Site, event : @rows.Event) -> Array[Skill] raise {
  let own : Array[@rows.Feedback] = @rows.select(
    self.db,
    "ORDER BY \"order\"",
    [],
  )
  if !own.is_empty() {
    return own.map(f => (f.abbr.unwrap_or(""), f.value.unwrap_or("")))
  }
  usual_feedback(event)
}

///|
/// What those are for an event without its own.
fn usual_feedback(event : @rows.Event) -> Array[Skill] {
  let style = ["Open", "Closed"]
    .iter()
    .map(kind => scoring_for(event, kind))
    .find_first(style => style is ("+" | "&" | "@"))
  usual_skills(style.unwrap_or("")).map(s => {
    (s.0, s.1.replace_all(old=ZERO_WIDTH_SPACE, new=""))
  })
}

///|
fn Site::score_sheets(
  self : Site,
  papersize : String?,
  people : Array[@rows.Person],
) -> Answer raise {
  let all : Array[@rows.Score] = @rows.select(self.db, "ORDER BY id", [])
  let sheets = if all.any(given) { self.all_sheets(all, people) } else { [] }
  self.print("scores", papersize, { "sheets": Json::array(sheets) })
}

///|
fn Site::all_sheets(
  self : Site,
  all : Array[@rows.Score],
  people : Array[@rows.Person],
) -> Array[Json] raise {
  let (heats, _) = couples(self.db, "1 = 1", [])
  heats.stable_sort_by((a, b) => a.number().abs().compare(b.number().abs()))
  let sheets = self.scored(all, heats)
  let studios = names_by_id(self.db, "SELECT id, name FROM studios", [])
  people
  .filter(p => p.id != 0)
  .filter_map(p => sheets.sheet(p, p.studio_id.bind(id => studios.get(id))))
}

///|
/// Everything there is to tell how these heats went.
fn Site::scored(
  self : Site,
  all : Array[@rows.Score],
  heats : Array[Couple],
) -> ScoreSheets raise {
  let dancing : Map[Int64, Array[Couple]] = Map([])
  let by_dance : Map[Int64, Array[Couple]] = Map([])
  for c in heats {
    by_dance.get_or_init(c.heat.dance_id, () => []).push(c)
    for p in c.on_floor() {
      dancing.get_or_init(p.id, () => []).push(c)
    }
  }
  let scores : Map[Int64, Array[@rows.Score]] = Map([])
  for s in all {
    if s.heat_id is Some(id) {
      scores.get_or_init(id, () => []).push(s)
    }
  }
  let judges : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE id IN (SELECT judge_id FROM scores)",
    [],
  )
  let multis : Array[@rows.Multi] = @rows.select(self.db, "ORDER BY id", [])
  let children : Map[Int64, Array[@rows.Multi]] = Map([])
  for m in multis {
    children.get_or_init(m.parent_id, () => []).push(m)
  }
  let event = self.event()
  {
    event,
    agenda: agenda(self.db),
    dancing,
    by_dance,
    scores,
    judges: by(judges, p => p.id),
    skills: self.skills(event),
    children,
    results: Map([]),
  }
}

///|
/// Every student's, by studio.
fn Site::all_score_sheets(self : Site, papersize : String?) -> Answer raise {
  let people = @rows.select(
    self.db,
    "WHERE type = 'Student' AND studio_id IN (SELECT id FROM studios) ORDER BY (SELECT s.name FROM studios s WHERE s.id = studio_id), name",
    [],
  )
  self.score_sheets(papersize, people)
}

///|
fn Site::person_score_sheet(
  self : Site,
  papersize : String?,
  id : Int64,
) -> Answer raise {
  self.score_sheets(papersize, [find(self.db, id)])
}

///|
fn Site::studio_score_sheets(
  self : Site,
  papersize : String?,
  id : Int64,
) -> Answer raise {
  let studio : @rows.Studio = find(self.db, id)
  let people = @rows.select(self.db, "WHERE studio_id = ? ORDER BY name", [
    Integer(studio.id),
  ])
  self.score_sheets(papersize, people)
}
