// Scores added up while judging goes on: by level, age and studio, for professionals and instructors, and in multi-dances.

///|
/// A set of columns (`ScoreTabulator`): the marks that heats of a category are given, the best first, and what each is worth.
priv struct Bucket {
  category : String
  /// Points given as such.
  number : Bool
  marks : Array[String]
  worth : Array[Int64]
}

///|
/// Closed heats' and then open ones', or one set if they're scored alike.
fn buckets(event : @rows.Event) -> Array[Bucket] {
  let together = event.closed_scoring == "=" ||
    event.heat_range_cat.unwrap_or(0) > 0
  let categories = if together { ["Open"] } else { ["Closed", "Open"] }
  categories.map(category => {
    let style = scoring_for(event, category)
    let (marks, worth) = match style {
      "1" => (["1", "2", "3", "F"], worth)
      "G" => (["GH", "G", "S", "B"], worth)
      "&" => (["5", "4", "3", "2", "1"], [5L, 4L, 3L, 2L, 1L])
      _ => ([], [])
    }
    { category, number: style == "#", marks, worth, }
  })
}

///|
let worth : Array[Int64] = [5L, 3L, 2L, 1L]

///|
/// Which columns a mark goes in, which of them it is, and its points.
fn tabulate(
  buckets : Array[Bucket],
  mark : String?,
  category : String?,
) -> (Int32, Int32?, Int64)? {
  guard mark is Some(mark) && !@web.is_blank(mark) else { return None }
  let place = (i : Int32) => {
    let bucket = buckets[i]
    if bucket.number {
      Some((i, None, @web.cast_int(mark).unwrap_or(0)))
    } else {
      bucket.marks.search(mark).map(at => (i, Some(at), bucket.worth[at]))
    }
  }
  match category {
    Some("Open") => place(buckets.length() - 1)
    Some("Closed") => place(0)
    // They have no columns of their own. Solos are scored in another way.
    Some("Multi") => {
      for i in 0..<buckets.length() {
        if place(i) is Some(found) {
          return Some(found)
        }
      }
      None
    }
    _ => None
  }
}

///|
/// Whoever these are the scores of, with how many of each mark, and what they come to.
priv struct Standing {
  who : Array[(String, String?)]
  counts : Array[Array[Int64]]
  mut points : Int64
  /// How many there are that count.
  mut scores : Int64
}

///|
fn Standing::new(
  who : Array[(String, String?)],
  buckets : Array[Bucket],
) -> Standing {
  {
    who,
    counts: buckets.map(b => Array::make(b.marks.length(), 0L)),
    points: 0,
    scores: 0,
  }
}

///|
fn Standing::add(
  self : Standing,
  found : (Int32, Int32?, Int64),
  count : Int64,
) -> Unit {
  let (bucket, column, points) = found
  if column is Some(column) {
    self.counts[bucket][column] += count
  }
  self.points += count * points
  self.scores += count
}

///|
fn Standing::name(self : Standing) -> String {
  self.who.map(w => w.0).join(" and ")
}

///|
/// The most points first. Those with as many are in order of their names.
fn best_first(list : Array[Standing]) -> Array[Standing] {
  let list = list.copy()
  list.stable_sort_by((a, b) => {
    match b.points.compare(a.points) {
      0 => a.name().lexical_compare(b.name())
      order => order
    }
  })
  list
}

///|
/// Students' scores: how many of a mark there are, for whom, and in what category of heat.
priv struct Tallied {
  /// 0 for followers, 1 for leaders, and 2 for couples, the follower first.
  group : Int32
  mark : String?
  category : String?
  students : Array[Int64]
  count : Int64
}

///|
let student_groups : Array[String] = ["Followers", "Leaders", "Couples"]

///|
/// `student_results`: those who dance with a professional, on their own, and students together. With strict scoring, only
/// for what they danced at their own level, and age.
fn Site::tallies(self : Site, event : @rows.Event) -> Array[Tallied] raise {
  let only = (level : String, age : String) => {
    if !event.strict_scoring {
      ""
    } else if event.track_ages {
      " AND \{level} = e.level_id AND \{age} = e.age_id"
    } else {
      " AND \{level} = e.level_id"
    }
  }
  let list = []
  let kinds = [
    (
      "e.follow_id, NULL",
      "f.type = 'Student' AND l.type = 'Professional'\{only("f.level_id", "f.age_id")}",
    ),
    (
      "e.lead_id, NULL",
      "l.type = 'Student' AND f.type = 'Professional'\{only("l.level_id", "l.age_id")}",
    ),
    (
      "e.follow_id, e.lead_id",
      "l.type = 'Student' AND f.type = 'Student' AND h.category IN ('Open', 'Closed')\{only("max(l.level_id, f.level_id)", "min(l.age_id, f.age_id)")}",
    ),
  ]
  for group, kind in kinds {
    let (students, which) = kind
    for
      r in self.db.query(
        "SELECT s.value, h.category, count(s.value), \{students} FROM scores s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE \{which} GROUP BY 1, 2, 4, 5 ORDER BY 1, 2, 4, 5",
        [],
      ) {
      list.push({
        group,
        mark: r[0].text(),
        category: r[1].text(),
        count: r[2].int().unwrap_or(0),
        students: [r[3], r[4]].filter_map(id => id.int()),
      })
    }
  }
  list
}

///|
/// A level or an age, and how each group of students does in it.
priv struct Rung {
  /// As it's called in links, and on the page with the best.
  name : String
  /// As it's called on the page with everyone.
  title : String
  groups : Array[Array[Standing]]
}

///|
/// Where a group's scores are on the page with everyone.
fn Rung::anchor(self : Rung, group : Int32) -> String {
  dashed("\{student_groups[group]}-\{self.name}")
}

///|
/// With anything but plain letters, digits and `_` made into dashes.
fn dashed(text : String) -> String {
  let out = StringBuilder()
  let mut dash = false
  for c in text {
    if c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_') {
      out.write_char(c)
      dash = false
    } else if !dash {
      out.write_char('-')
      dash = true
    }
  }
  out.to_string()
}

///|
/// The best of a group: more than one, if they have as many points.
fn best(list : Array[Standing]) -> Array[Standing] {
  match list {
    [first, ..] => list.filter(s => s.points == first.points)
    [] => []
  }
}

///|
/// What the page of scores by level, or by age, is for.
priv enum Ladder {
  Levels
  Ages
}

///|
fn Ladder::name(self : Ladder) -> String {
  match self {
    Levels => "level"
    Ages => "age"
  }
}

///|
/// Students' names, with links. Of two with the same last name, the first goes by their first.
fn Site::named(
  self : Site,
  students : Array[@rows.Person],
) -> Array[(String, String?)] {
  students.mapi((i, p) => {
    let name = match students {
      [one, two] if i == 0 &&
        one.name.split(",").next() == two.name.split(",").next() =>
        first_name(p.name)
      _ => display_name(p.name)
    }
    (name, Some(self.person_path(p.id)))
  })
}

///|
/// How students do at each level, or age. A couple's is the higher of theirs.
fn Site::ladder(
  self : Site,
  event : @rows.Event,
  buckets : Array[Bucket],
  by_ : Ladder,
) -> Array[Rung] raise {
  let rungs : Array[(Int64, String, String)] = match by_ {
    Levels => {
      let levels : Array[@rows.Level] = @rows.select(self.db, "ORDER BY id", [])
      levels.map(l => (l.id, l.name, l.name))
    }
    Ages => {
      let ages : Array[@rows.Age] = @rows.select(self.db, "ORDER BY id", [])
      ages.map(a => {
        let says = a.description.unwrap_or("")
        (a.id, says, "\{a.category.unwrap_or("")} (\{says})")
      })
    }
  }
  let students : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE type = 'Student'",
    [],
  )
  let students = by(students, p => p.id)
  let found : Map[(Int64, Int32), Map[Array[Int64], Standing]] = Map([])
  for t in self.tallies(event) {
    let who = t.students.filter_map(id => students.get(id))
    let at = who
      .iter()
      .map(p => {
        let id = match by_ {
          Levels => p.level_id
          Ages => p.age_id
        }
        id.unwrap_or(-1)
      })
      .maximum()
      .unwrap_or(-1)
    // Someone without an age is with the youngest.
    let rung = match (rungs.iter().find_first(r => r.0 == at), by_) {
      (Some(rung), _) => rung
      (None, Ages) if !rungs.is_empty() => rungs[0]
      _ => continue
    }
    let standing = found
      .get_or_init((rung.0, t.group), () => Map([]))
      .get_or_init(t.students, () => Standing::new(self.named(who), buckets))
    if tabulate(buckets, t.mark, t.category) is Some(place) {
      standing.add(place, t.count)
    }
  }
  rungs.map(r => {
    name: r.1,
    title: r.2,
    groups: Array::makei(student_groups.length(), group => {
      match found.get((r.0, group)) {
        Some(list) => best_first(list.values().to_array())
        None => []
      }
    }),
  })
}

///|
/// The part of a page of scores that's sent again when one is saved, and the name it goes by.
priv struct Scores {
  id : String
  list : @web.Html
}

///|
fn Site::ladder_scores(
  self : Site,
  by_ : Ladder,
  details : Bool,
) -> Scores raise {
  let event = self.event()
  let buckets = buckets(event)
  let rungs = self.ladder(event, buckets, by_)
  {
    id: "scores-by-\{by_.name()}",
    list: if details {
      scores_all(by_, buckets, rungs)
    } else {
      scores_top(self, by_, rungs)
    },
  }
}

///|
/// A studio's scores at a level, or all of them. Counted in halves, as a couple's are shared between their studios.
priv struct StudioLevel {
  name : String
  studios : Array[Standing]
}

///|
/// Halves as a whole number, a half going up.
fn half_up(n : Int64) -> Int64 {
  (n + 1) / 2
}

///|
/// The average, with two places.
fn Standing::average(self : Standing) -> String {
  if self.scores == 0 {
    return "0.00"
  }
  let cents = (self.points * 200 + self.scores) / (self.scores * 2)
  "\{cents / 100}.\{(cents % 100).to_string().pad_start(2, '0')}"
}

///|
/// How much of a set of columns is one mark, in percent.
fn part_of_all(count : Int64, all : Array[Int64]) -> String {
  let sum = all.fold(init=0L, (a, b) => a + b)
  "\{(count * 200 + sum) / (sum * 2)}%"
}

///|
fn StudioLevel::by_average(self : StudioLevel) -> Array[Standing] {
  let list = self.studios.copy()
  // Without dividing: a / b > c / d if a * d > c * b.
  let times = (a : Standing, b : Standing) => a.points * b.scores.max(1)
  list.stable_sort_by((a, b) => {
    match times(b, a).compare(times(a, b)) {
      0 => a.name().lexical_compare(b.name())
      order => order
    }
  })
  list
}

///|
fn Site::studio_scores(self : Site) -> Scores raise {
  let event = self.event()
  let buckets = buckets(event)
  let levels : Array[@rows.Level] = @rows.select(self.db, "ORDER BY id", [])
  let of = Map([])
  for
    r in self.db.query(
      "SELECT p.id, p.level_id, s.name FROM people p JOIN studios s ON s.id = p.studio_id WHERE p.type = 'Student'",
      [],
    ) {
    if r is [Integer(id), level, name, ..] {
      of[id] = (level.int(), name.text().unwrap_or(""))
    }
  }
  let all : Map[String, Standing] = Map([])
  let found : Map[Int64, Map[String, Standing]] = Map([])
  for t in self.tallies(event) {
    let count = if t.students.length() == 1 { t.count * 2 } else { t.count }
    for id in t.students {
      guard of.get(id) is Some((level, studio)) else { continue }
      let new = () => Standing::new([(studio, None)], buckets)
      let rows = [all.get_or_init(studio, new)]
      if level is Some(level) {
        rows.push(
          found.get_or_init(level, () => Map([])).get_or_init(studio, new),
        )
      }
      if tabulate(buckets, t.mark, t.category) is Some(place) && place.2 > 0 {
        for row in rows {
          row.add(place, count)
        }
      }
    }
  }
  let list = (studios : Map[String, Standing]) => {
    best_first(studios.values().to_array())
  }
  let parts : Array[StudioLevel] = levels.map(l => {
    name: l.name,
    studios: list(found.get(l.id).unwrap_or(Map([]))),
  })
  parts.push({ name: "Total", studios: list(all), })
  {
    id: "scores-by-studio",
    list: scores_studios(buckets, parts.filter(p => !p.studios.is_empty())),
  }
}

///|
/// A couple's scores in a competition: their points, with how many of each mark, or their place and what it's made of.
priv struct Contender {
  couple : Couple
  mut points : Int64
  counts : Array[Int64]
  dances : Array[(String, Double)]
}

///|
/// A competition, and how everyone does in it.
priv struct Contest {
  /// Its first heat's.
  number : Double
  dance : Int64
  name : String
  /// Where it is on the page with everyone.
  anchor : String
  /// Whether couples have places, and not points.
  skating : Bool
  couples : Array[Contender]
}

///|
/// Adds a judge's mark. A number is its points.
fn Contender::add(
  self : Contender,
  marks : Array[String],
  mark : String?,
) -> Unit {
  if mark is Some(mark) && marks.search(mark) is Some(at) {
    self.counts[at] += 1
    self.points += worth[at]
  }
}

///|
/// The marks that there are columns for. Feedback has none, nor do numbers.
fn columns_of(scoring : String) -> Array[String] {
  marks(scoring).filter(m => m != "")
}

///|
fn Array::most_first(self : Array[Contender]) -> Unit {
  self.stable_sort_by((a, b) => {
    match b.points.compare(a.points) {
      0 => a.couple.lead.name.lexical_compare(b.couple.lead.name)
      order => order
    }
  })
}

///|
/// Every competition's, in the order they're danced. Parts of one that's split are on their own.
fn Site::contests(self : Site) -> Array[Contest] raise {
  let dances : Array[@rows.Dance] = @rows.select(
    self.db,
    "WHERE name IN (SELECT name FROM dances WHERE multi_category_id IS NOT NULL AND \"order\" >= 1) ORDER BY id",
    [],
  )
  let these = "dance_id IN (SELECT id FROM dances WHERE name IN (SELECT name FROM dances WHERE multi_category_id IS NOT NULL AND \"order\" >= 1))"
  let (heats, _) = couples(self.db, these, [])
  let all : Array[@rows.Score] = @rows.select(
    self.db,
    "WHERE heat_id IN (SELECT id FROM heats WHERE \{these}) ORDER BY id",
    [],
  )
  let scored = self.scored(all, heats)
  let parts : Array[@rows.MultiLevel] = @rows.select(
    self.db,
    "ORDER BY id DESC",
    [],
  )
  let parts = by(parts, p => p.dance_id)
  let list = dances.filter_map(d => {
    scored.contest(d, parts.get(d.id).map(p => p.name))
  })
  list.stable_sort_by((a, b) => a.number.compare(b.number))
  list
}

///|
/// How a competition went, if it's been danced and scored. `part`: which part of one that's split.
/// `skating`: whether it's by its places, if that's known.
fn ScoreSheets::contest(
  self : ScoreSheets,
  dance : @rows.Dance,
  part : String?,
  skating? : Bool,
) -> Contest? {
  let event = self.event
  let marks = columns_of(event.multi_scoring)
  let heats = self.by_dance.get(dance.id).unwrap_or([])
  let numbers : Array[Double] = []
  for c in heats {
    if c.number() > 0 && !numbers.contains(c.number()) {
      numbers.push(c.number())
    }
  }
  guard numbers is [first, ..] else { return None }
  let skating = skating.unwrap_or(dance.semi_finals && numbers.length() == 1)
  let couples : Map[Int64, Contender] = Map([])
  let new = (c : Couple) => {
    let new : Contender = {
      couple: c,
      points: 0,
      counts: Array::make(marks.length(), 0L),
      dances: [],
    }
    new
  }
  if skating {
    let results = self.results_of(dance)
    for c in heats {
      if results.get(c.entry.id) is Some(result) {
        couples[c.entry.id] = {
          ..new(c),
          points: result.place.to_int64(),
          dances: result.dances,
        }
      }
    }
  } else {
    for c in heats {
      for s in self.scores.get(c.heat.id).unwrap_or([]) {
        let row = couples.get_or_init(c.entry.id, () => new(c))
        if event.multi_scoring == "#" {
          row.points += s.value.bind(@web.cast_int).unwrap_or(0)
        } else {
          row.add(marks, s.value)
        }
      }
    }
  }
  if couples.is_empty() {
    return None
  }
  let couples = couples.values().to_array()
  couples.most_first()
  if skating {
    couples.stable_sort_by((a, b) => a.points.compare(b.points))
  }
  let heat = if numbers.length() == 1 {
    "Heat \{number_text(first)}: "
  } else {
    ""
  }
  Some({
    number: first,
    dance: dance.id,
    name: "\{heat}\{dance.name}\{part.map(p => " (\{p})").unwrap_or("")}\{if skating { " - Scrutineering" } else { "" }}",
    anchor: contest_anchor(dance.name, part),
    skating,
    couples,
  })
}

///|
fn Site::multi_scores(self : Site, details : Bool) -> Scores raise {
  let event = self.event()
  let contests = self.contests()
  {
    id: "multis-scores",
    list: if details {
      multis_all(self, event, columns_of(event.multi_scoring), contests)
    } else {
      multis_top(self, event, contests)
    },
  }
}

///|
/// Professionals who dance with each other, by dance or by category, whichever tells more of their heats apart.
fn Site::pro_scores(self : Site) -> Scores raise {
  let event = self.event()
  let (heats, _) = couples(
    self.db,
    "id IN (SELECT heat_id FROM scores) AND entry_id IN (SELECT e.id FROM entries e JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE l.type = 'Professional' AND f.type = 'Professional')",
    [],
  )
  let heats = by(heats, c => c.heat.id)
  let scores : Array[@rows.Score] = @rows.select(self.db, "ORDER BY id", [])
  let scores = scores.filter_map(s => {
    s.heat_id.bind(id => heats.get(id)).map(c => (c, s))
  })
  let marks = columns_of(
    scoring_for(
      event,
      match scores {
        [(c, _), ..] => c.heat.category.unwrap_or("Open")
        [] => "Open"
      },
    ),
  )
  let agenda = agenda(self.db)
  // Each heat goes by the first of its dances that was scored.
  let names : Map[Double, (String, String)] = Map([])
  for x in scores {
    let (c, _) = x
    if !names.contains(c.number()) {
      let dance = agenda.dances.get(c.heat.dance_id)
      let dance = dance.map(d => d.name).unwrap_or("")
      let category = agenda.category(c.placed()).map(c => c.name)
      names[c.number()] = (category.unwrap_or(dance), dance)
    }
  }
  let several = (name : ((String, String)) -> String) => {
    Map::from_iter(names.values().map(n => (name(n), ()))).length()
  }
  let by_category = several(n => n.0) >= several(n => n.1)
  let found : Map[String, Map[Int64, Contender]] = Map([])
  for x in scores {
    let (c, s) = x
    let name = names.get(c.number()).unwrap_or(("", ""))
    found
    .get_or_init(if by_category { name.0 } else { name.1 }, () => Map([]))
    .get_or_init(c.entry.id, () => {
      couple: c,
      points: 0,
      counts: Array::make(marks.length(), 0L),
      dances: [],
    })
    .add(marks, s.value)
  }
  let list = found
    .iter()
    .map(x => {
      let couples = x.1.values().to_array()
      couples.most_first()
      (x.0, couples)
    })
    .to_array()
  { id: "pros-scores", list: scores_pros(self, marks, list), }
}

///|
/// What an instructor's couples have been told, by the abbreviation of each skill.
priv struct Told {
  person : @rows.Person
  mut scores : Int64
  good : Map[String, Int64]
  bad : Map[String, Int64]
}

///|
/// The scores of those that an instructor dances with, or teaches. An event may collect feedback for some heats, and
/// marks for others.
fn Site::instructor_scores(self : Site) -> Scores raise {
  let event = self.event()
  let buckets = buckets(event)
  let pros : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE type = 'Professional'",
    [],
  )
  let pros = by(pros, p => p.id)
  let whose = [
    "e.follow_id FROM scores s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id",
    "e.lead_id FROM scores s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id",
    "e.instructor_id FROM scores s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id",
  ]
  let feedback = if ["Open", "Closed"]
    .iter()
    .any(c => scoring_for(event, c) is ("+" | "&" | "@")) {
    let told : Map[Int64, Told] = Map([])
    for from in whose {
      for r in self.db.query("SELECT s.good, s.bad, \{from}", []) {
        guard r[2].int().bind(id => pros.get(id)) is Some(person) else {
          continue
        }
        let row = told.get_or_init(person.id, () => {
          person,
          scores: 0,
          good: Map([]),
          bad: Map([]),
        })
        row.scores += 1
        for x in [(r[0], row.good), (r[1], row.bad)] {
          for skill in words(x.0.text()) {
            x.1[skill] = x.1.get(skill).unwrap_or(0) + 1
          }
        }
      }
    }
    let list = told.values().to_array()
    list.stable_sort_by((a, b) => {
      match b.scores.compare(a.scores) {
        0 =>
          display_name(a.person.name).lexical_compare(
            display_name(b.person.name),
          )
        order => order
      }
    })
    Some(list)
  } else {
    None
  }
  let points = if buckets.iter().any(b => b.number || !b.marks.is_empty()) {
    let found : Map[Int64, Standing] = Map([])
    for from in whose {
      for r in self.db.query("SELECT s.value, h.category, \{from}", []) {
        if r[2].int().bind(id => pros.get(id)) is Some(person) &&
          tabulate(buckets, r[0].text(), r[1].text()) is Some(place) {
          found
          .get_or_init(person.id, () => {
            Standing::new(self.named([person]), buckets)
          })
          .add(place, 1)
        }
      }
    }
    Some(best_first(found.values().to_array()))
  } else {
    None
  }
  {
    id: "instructor-scores",
    list: scores_instructors(
      self,
      buckets,
      self.skills(event),
      feedback,
      points,
    ),
  }
}

///|
/// Which scores a page has, by its address after `scores`.
fn Site::scores_at(self : Site, name : String, details : Bool) -> Scores? raise {
  match (name, details) {
    ("by-level", _) => Some(self.ladder_scores(Levels, details))
    ("by-age", _) => Some(self.ladder_scores(Ages, details))
    ("multis", _) => Some(self.multi_scores(details))
    ("by-studio", false) => Some(self.studio_scores())
    ("pros", false) => Some(self.pro_scores())
    ("instructor", false) => Some(self.instructor_scores())
    _ => None
  }
}

///|
/// A page of scores. It asks again, by POST, when one is saved.
fn Site::scores_page(
  self : Site,
  page : Page,
  name : String,
  details : Bool,
) -> Page raise {
  guard self.scores_at(name, details) is Some(scores) else { raise NotFound }
  let updated = self.db.value("SELECT max(updated_at) FROM scores", [])
  page.showing(
    scores_page(
      self,
      page,
      name,
      details,
      updated.text().map(t => "\{t[:19]} UTC"),
      name == "multis" &&
      self.db.count("SELECT count(*) FROM dances WHERE semi_finals", []) > 0,
      scores.list,
    ),
  )
}

///|
fn Site::scores_again(
  self : Site,
  name : String,
  details : Bool,
) -> Answer raise {
  guard self.scores_at(name, details) is Some(scores) else { raise NotFound }
  let update : Broadcast = {
    stream: "",
    action: "replace",
    target: scores.id,
    content: scores.list,
  }
  { response: update.response(), broadcasts: [], }
}

///|
/// A number with a comma between its thousands.
fn commas(n : Int64) -> String {
  let digits = n.abs().to_string()
  let out = StringBuilder()
  if n < 0 {
    out.write_char('-')
  }
  for i, c in digits {
    if i > 0 && (digits.length() - i) % 3 == 0 {
      out.write_char(',')
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
/// Closed heats' columns are shaded, to tell them from open ones'.
fn Bucket::shade(self : Bucket) -> String {
  if self.category == "Closed" {
    "bg-slate-200"
  } else {
    ""
  }
}

///|
fn blank_if_none(n : Int64) -> String {
  if n == 0 {
    ""
  } else {
    n.to_string()
  }
}

///|
fn Standing::cells(self : Standing) -> Array[Array[String]] {
  self.counts.map(list => list.map(blank_if_none))
}

///|
/// Everyone with a place, or whoever has the most points.
fn Contest::top(self : Contest) -> Array[Contender] {
  match self.couples {
    [first, ..] if !self.skating =>
      self.couples.filter(c => c.points == first.points)
    all => all
  }
}

///|
/// The columns after the names: the dances, or the marks.
fn Contest::columns(self : Contest, marks : Array[String]) -> Array[String] {
  if !self.skating {
    return marks
  }
  // Whoever has a place in the most dances has them in order.
  let couples = self.couples.copy()
  couples.stable_sort_by((a, b) => b.dances.length().compare(a.dances.length()))
  let names = []
  for c in couples {
    for d in c.dances {
      if !names.contains(d.0) {
        names.push(d.0)
      }
    }
  }
  names
}

///|
fn Contest::cells(self : Contest, c : Contender) -> Array[String] {
  if self.skating {
    self
    .columns([])
    .map(name => {
      c.dances
      .iter()
      .find_first(d => d.0 == name)
      .map(d => number_text(d.1))
      .unwrap_or("")
    })
  } else {
    c.counts.map(blank_if_none)
  }
}

///|
/// Where a competition is on the page with everyone.
fn contest_anchor(name : String, part : String?) -> String {
  "\{dashed(name)}\{part.map(p => "-\{dashed(p)}").unwrap_or("")}"
}
