///|
/// The score a judge is changing, before it's changed.
priv struct Judging {
  /// Whether it's a student's for a whole category, which keeps the mark in `good`.
  whole : Bool
  /// Whether each part of the score has a name: a solo's Technique, Execution and so on.
  parts : Bool
  /// Whether judges are assigned couples. A score without anything in it still says whose they are.
  assigned : Bool
}

///|
/// What becomes of a score.
priv enum Outcome {
  Keep(@scoring.ScoreValues)
  /// Nothing's left in it.
  Drop(@scoring.ScoreValues)
  /// The judge cleared the mark.
  Clear
}

///|
/// A score that can't be saved, and why, as the page's scripts read it.
fn refused(why : String, status : Int32) -> Answer {
  let body : Json = { "error": Json::string(why) }
  { response: @web.Response::json(body.stringify(), status~), broadcasts: [], }
}

///|
/// Changes this judge's score for a heat, or, if judges score whole categories, for a student in
/// the heat's category. It's made if there isn't one. Answers with the score.
fn Site::judge_score(
  self : Site,
  id : Int64,
  params : @web.Params,
  change : (Judging, @scoring.ScoreValues) -> Outcome raise,
) -> Answer raise {
  let judge : @rows.Person = find(self.db, id)
  let whole_number = name => params.get(name).bind(@web.cast_int)
  let event = self.event()
  let (found, _) = couples(self.db, "id = ?", [
    Integer(whole_number("heat").unwrap_or(0)),
  ])
  guard found is [couple, ..] else { raise NotFound }
  self.db.transaction(() => {
    let category = if event.student_judge_assignments {
      let agenda = agenda(self.db)
      agenda
      .place(couple.placed())
      .bind(p => agenda.categories.get(p.category))
      .filter(c => c.use_category_scoring)
    } else {
      None
    }
    let key : @scoring.ScoreKey = match category {
      None =>
        {
          heat_id: Some(couple.heat.id),
          slot: whole_number("slot"),
          person_id: None,
        }
      Some(category) =>
        {
          heat_id: Some(-category.id),
          slot: None,
          person_id: Some(self.student_judged(couple, params)),
        }
    }
    let store : @scoring.Store = { db: self.db, }
    let held = match store.held_by_key(judge.id, key) {
      Some(held) => held
      None => {
        let blank : @scoring.ScoreValues = {
          value: None,
          good: None,
          bad: None,
          comments: None,
        }
        store.create_score(None, judge.id, key, blank)
        guard store.held_by_key(judge.id, key) is Some(held) else {
          raise NotFound
        }
        held
      }
    }
    let judging = {
      whole: category is Some(_),
      parts: couple.heat.category == Some("Solo") && event.solo_scoring == "4",
      assigned: event.assign_judges > 0,
    }
    let outcome = change(judging, held.values)
    let row : @rows.Score = find(self.db, held.id)
    let with_values = (row : @rows.Score, v : @scoring.ScoreValues) => {
      ..row,
      value: v.value,
      good: v.good,
      bad: v.bad,
      comments: v.comments,
    }
    let (row, told) = match outcome {
      Keep(values) => {
        store.give(held, values)
        let row : @rows.Score = find(self.db, held.id)
        (row, values.said())
      }
      Drop(values) => {
        store.destroy_score(held.id)
        // Nobody is told, as in showcase: open score pages show the feedback until something else is saved.
        (with_values(row, values), false)
      }
      Clear => {
        store.destroy_score(held.id)
        (row, held.values.said())
      }
    }
    {
      response: @web.Response::json(score_json(row).stringify()),
      broadcasts: if told {
        [self.score_update()]
      } else {
        []
      },
    }
  }) catch {
    NoStudent => refused("No student found for category scoring", 422)
    e => raise e
  }
}

///|
/// With category scoring, neither of the couple is a student.
priv suberror NoStudent {
  NoStudent
}

///|
/// The student to score: the one the page names, or whichever of the couple is one.
fn Site::student_judged(
  self : Site,
  couple : Couple,
  params : @web.Params,
) -> Int64 raise {
  if params.get("student_id") is Some(id) {
    let student : @rows.Person = find(self.db, @web.cast_int(id).unwrap_or(0))
    return student.id
  }
  guard [couple.lead, couple.follow].iter().find_first(is_student)
    is Some(student) else {
    raise NoStudent
  }
  student.id
}

///|
/// A score as the page's scripts read it.
fn score_json(s : @rows.Score) -> Json {
  let text = (t : String?) => {
    t.map(t => Json::string(t)).unwrap_or(Json::null())
  }
  let number = (n : Int64?) => {
    n.map(n => Json::number(n.to_double())).unwrap_or(Json::null())
  }
  // 2026-12-24T14:13:07.618Z
  let time = (t : String) => {
    text(Some("\{t[:10]}T\{t[11:t.length().min(23)]}Z"))
  }
  {
    "id": number(Some(s.id)),
    "bad": text(s.bad),
    "comments": text(s.comments),
    "created_at": time(s.created_at),
    "good": text(s.good),
    "heat_id": number(s.heat_id),
    "judge_id": number(Some(s.judge_id)),
    "person_id": number(s.person_id),
    "slot": number(s.slot),
    "updated_at": time(s.updated_at),
    "value": text(s.value),
  }
}

///|
fn blank(text : String?) -> Bool {
  text.map(@web.is_blank).unwrap_or(true)
}

///|
/// A mark, or comments (`scores#post`).
fn Site::post_score(
  self : Site,
  judge : Int64,
  params : @web.Params,
) -> Answer raise {
  self.judge_score(judge, params, (judging, was) => {
    if params.get("comments") is Some(comments) {
      let comments = if comments == "" { None } else { Some(comments) }
      let now = { ..was, comments, }
      let marked = if judging.whole {
        now.good is Some(_)
      } else {
        [now.value, now.good, now.bad].any(v => v is Some(_))
      }
      return if marked || judging.assigned || !blank(comments) {
        Keep(now)
      } else {
        Drop(now)
      }
    }
    let mark = params.get("score")
    let parts = match params.get("name") {
      Some(name) if judging.parts && !judging.whole =>
        Some(with_part(was.value, name, mark))
      _ => None
    }
    // Clearing one part of a solo's score leaves the others.
    let marked = match parts {
      Some(parts) => parts.values().any(part => !blank_part(part))
      None => !blank(mark)
    }
    if !marked && blank(was.comments) && !judging.assigned {
      return Clear
    }
    if judging.whole {
      return Keep({ ..was, good: mark, })
    }
    let value = match parts {
      Some(parts) => Some(Json::object(parts).stringify())
      None => mark
    }
    Keep({ ..was, value, })
  })
}

///|
/// A solo's score with one of its parts changed. They're kept together, as JSON.
fn with_part(
  score : String?,
  name : String,
  mark : String?,
) -> Map[String, Json] {
  let parts : Map[String, Json] = match score {
    Some(['{', ..] as text) =>
      match (Some(@json.parse(text)) catch { _ => None }) {
        Some(Object(parts)) => parts
        _ => Map([])
      }
    _ => Map([])
  }
  parts[name] = mark.map(m => Json::string(m)).unwrap_or(Json::null())
  parts
}

///|
fn blank_part(part : Json) -> Bool {
  match part {
    Null => true
    String(text) => blank(Some(text))
    _ => false
  }
}

///|
/// Something a couple did well or could do better, or an overall mark (`scores#post_feedback`).
/// Giving it again takes it back.
fn Site::post_feedback(
  self : Site,
  judge : Int64,
  params : @web.Params,
) -> Answer raise {
  self.judge_score(judge, params, (judging, was) => {
    let now = if params.get("good") is Some(skill) {
      let (good, bad) = toggled(was.good, was.bad, skill)
      { ..was, good, bad, }
    } else if params.get("bad") is Some(skill) {
      let (bad, good) = toggled(was.bad, was.good, skill)
      { ..was, good, bad, }
    } else if params.get("value") is Some(mark) {
      { ..was, value: if was.value == Some(mark) { None } else { Some(mark) }, }
    } else {
      raise @web.BadRequest("good, bad or value is missing")
    }
    if judging.assigned ||
      [now.value, now.good, now.bad].any(v => v is Some(_)) ||
      !blank(now.comments) {
      Keep(now)
    } else {
      Drop(now)
    }
  })
}

///|
/// `skill` added to one list, in order, or taken off it. It can't be on the other as well.
fn toggled(
  list : String?,
  other : String?,
  skill : String,
) -> (String?, String?) {
  let words = (list : String?) => {
    list
    .unwrap_or("")
    .split(" ")
    .map(w => w.to_owned())
    .filter(w => w != "")
    .to_array()
  }
  let joined = (list : Array[String]) => {
    if list.is_empty() {
      None
    } else {
      Some(list.join(" "))
    }
  }
  let without = (list : Array[String]) => list.filter(w => w != skill)
  let on = words(list)
  let off = words(other)
  let on = if on.contains(skill) {
    without(on)
  } else {
    let more = [..on, skill]
    more.sort_by((a, b) => a.lexical_compare(b))
    more
  }
  (joined(on), if off.contains(skill) { joined(without(off)) } else { other })
}

///|
/// A couple in a final dropped on another takes its place, and those between move up or down one
/// (`scores#update_rank`). Answers with the ranks redrawn.
fn Site::update_rank(
  self : Site,
  id : Int64,
  params : @web.Params,
) -> Answer raise {
  let judge : @rows.Person = find(self.db, id)
  let heat = name => {
    let id = params.get(name).bind(@web.cast_int).unwrap_or(0)
    let heat : @rows.Heat? = @rows.by_id(self.db, id)
    heat
  }
  guard heat("source") is Some(source) else { raise NotFound }
  let target = heat("target")
  if target is Some(target) && target.dance_id != source.dance_id {
    // Several competitions can share a final. Each has its own ranks.
    return {
      response: @web.Response::html(@web.Html::empty()),
      broadcasts: [],
    }
  }
  // The list's own id: slot-2
  let slot = params
    .get("id")
    .bind(id => id.strip_prefix("slot-"))
    .bind(n => @web.cast_int(n.to_owned()))
  let number = source.number.unwrap_or(0)
  let (all, _) = couples(self.db, "number = ?", [Real(number)])
  let agenda = agenda(self.db)
  let multis : Array[@rows.Multi] = @rows.select(self.db, "ORDER BY id", [])
  let length = all
    .get(0)
    .bind(c => agenda.whole(multis, c.heat.dance_id))
    .bind(d => d.heat_length)
  let (ranking, scored) = self.db.transaction(() => {
    let open = () => self.final_of(judge.id, number, all, slot, length, agenda)
    let was = open()
    let store : @scoring.Store = { db: self.db, }
    // Those competing, in order, and the score that holds each one's rank.
    let ranked = []
    for c in was.couples {
      let key : @scoring.ScoreKey = {
        heat_id: Some(c.heat.id),
        slot,
        person_id: None,
      }
      if c.heat.dance_id == source.dance_id &&
        store.held_by_key(judge.id, key) is Some(held) {
        ranked.push(held)
      }
    }
    ranked.sort_by((a, b) => (rank_of(a), a.id).compare((rank_of(b), b.id)))
    let rank = (heat : Int64) => {
      ranked
      .iter()
      .find_first(h => h.key.heat_id == Some(heat))
      .map(h => rank_of(h))
    }
    guard target is Some(target) &&
      rank(source.id) is Some(from) &&
      rank(target.id) is Some(to) else {
      return (was, was.scored)
    }
    let moved = ranked.filter(h => {
      let n = rank_of(h)
      n >= from.min(to) && n <= from.max(to)
    })
    let count = moved.length()
    for i, held in moved {
      let from_whom = if from > to {
        (i + 1) % count
      } else {
        (i + count - 1) % count
      }
      let value = Some(rank_of(moved[from_whom]).to_string())
      store.give(held, { ..held.values, value, })
    }
    (open(), true)
  })
  let update : Broadcast = {
    stream: "",
    action: "replace",
    target: "rank-heat-container",
    content: heat_ranks(self, judge.id, self.event(), slot, ranking, false),
  }
  let response = {
    ..@web.Response::text(update.markup()),
    headers: [("Content-Type", "text/vnd.turbo-stream.html; charset=utf-8")],
  }
  { response, broadcasts: if scored { [self.score_update()] } else { [] }, }
}
