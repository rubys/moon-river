// How a competition's places were worked out, a step at a time, for those who ask. Places themselves come from
// skating.mbt. For a dance this goes through the rulebook's own procedure instead, and a test has the two agree.

///|
/// What's been done so far, and what couples are called in it.
priv struct Story {
  steps : Array[String]
  name : (Int64) -> String
}

///|
fn Story::tell(self : Story, step : String) -> Unit {
  self.steps.push(step)
}

///|
fn Story::names(self : Story, couples : Array[Int64]) -> String {
  couples.map(self.name).join(", ")
}

///|
/// Couples being placed in one dance, or in several counted as one.
priv struct Placing {
  /// Each couple's marks, for those who are still to be placed.
  marks : Map[Int64, Array[Int64]]
  /// How many judges are most of them.
  majority : Int32
  /// The last place to look at.
  last : Int64
  places : Map[Int64, Double]
  mut next : Int32
  story : Story
}

///|
/// Gives couples the next place, or a share of those they take up. Returns which.
fn Placing::put(self : Placing, couples : Array[Int64]) -> String {
  let n = couples.length()
  let place = self.next.to_double() + (n - 1).to_double() / 2.0
  for id in couples {
    self.places[id] = place
    self.marks.remove(id)
  }
  self.next += n
  number_text(place)
}

///|
/// Who has `place` or better from most judges (rules 5 to 8). Of those, more such marks are better, then
/// a lower sum of them, and then the same for the next place.
fn Placing::runoff(
  self : Placing,
  couples : Array[Int64],
  place : Int64,
) -> Unit {
  let story = self.story
  let good = id => self.marks.get(id).unwrap_or([]).filter(m => m <= place)
  let most = couples
    .map(id => (id, good(id).length()))
    .filter(x => x.1 >= self.majority)
  for x in most {
    story.tell(
      "- \{(story.name)(x.0)}: \{counted(x.1, "mark", "marks")} for place \{place} or better",
    )
  }
  if most.is_empty() {
    story.tell(
      "- No competitors have a majority (\{counted(self.majority, "mark", "marks")}) at place \{place}",
    )
    story.tell("Rule 8: No action taken - continuing to next place")
  }
  for group in alike(most).rev() {
    let names = story.names(group)
    if group.length() == 1 {
      let count = good(group[0]).length()
      let rank = self.put(group)
      story.tell(
        "Rule 6: \{names} has clear majority (\{counted(count, "mark", "marks")}) - assigned rank \{rank}",
      )
      continue
    }
    let sum = id => good(id).fold(init=0L, (a, b) => a + b)
    for tied in alike(group.map(id => (id, sum(id)))) {
      let names = story.names(tied)
      let sum = sum(tied[0])
      if tied.length() == 1 {
        let rank = self.put(tied)
        story.tell(
          "Rule 7(a): \{names} has lowest sum (\{sum}) - assigned rank \{rank}",
        )
      } else if place < self.last {
        story.tell(
          "Rule 7(b): Tie between \{names} (sum=\{sum}) - examining next place",
        )
        self.runoff(tied, place + 1)
      } else {
        let rank = self.put(tied)
        story.tell(
          "Rule 7(c): Unbreakable tie between \{names} - all assigned rank \{rank}",
        )
      }
    }
  }
}

///|
/// Places by the rulebook's own procedure, as showcase works them out: a second opinion on `places`, that says why.
fn runoff_places(
  story : Story,
  marks : Map[Int64, Array[Int64]],
  majority : Int32,
  first~ : Int64 = 1,
  last? : Int64,
) -> Map[Int64, Double] {
  let last = match last {
    Some(last) => last
    None => marks.values().flat_map(list => list.iter()).maximum().unwrap_or(0)
  }
  let placing : Placing = {
    marks: marks.copy(),
    majority,
    last,
    places: Map([]),
    next: 1,
    story,
  }
  for place = first; place <= last && !placing.marks.is_empty(); {
    story.tell("Examining place \{place}:")
    placing.runoff(placing.marks.keys().to_array(), place)
    continue place + 1
  }
  placing.places
}

///|
/// A competition, and how its places came about.
priv struct Calculations {
  contest : Contest?
  setup : Array[String]
  /// What's told of each of its dances.
  dances : Array[(String, Array[String])]
  compilation : Array[String]
  placed : Int32
}

///|
fn Site::calculations(
  self : Site,
  dance : @rows.Dance,
  part : String?,
) -> Calculations raise {
  let (heats, _) = couples(self.db, "dance_id = ?", [Integer(dance.id)])
  let all : Array[@rows.Score] = @rows.select(
    self.db,
    "WHERE heat_id IN (SELECT id FROM heats WHERE dance_id = ?) ORDER BY id",
    [Integer(dance.id)],
  )
  let scored = self.scored(all, heats)
  let judged = scored.judged(dance)
  let results = scored.results_of(dance)
  // By their numbers, unless that's not enough to tell them apart.
  let who = by(heats, c => c.entry.id)
  let event = self.event()
  let backs : Map[Int64, Int32] = Map([])
  for c in who.values() {
    if c.lead.back is Some(back) {
      backs[back] = backs.get(back).unwrap_or(0) + 1
    }
  }
  let name = (id : Int64) => {
    guard who.get(id) is Some(c) else { "" }
    match c.lead.back {
      Some(back) if backs.get(back) == Some(1) => "#\{back}"
      _ => c.names(event).map(p => display_name(p.name)).join(" and ")
    }
  }
  let setup = [
    "Processing \{dance.name} with \{counted(heats.length(), "entry", "entries")}",
    "Found \{counted(judged.judges, "judge", "judges")} and \{counted(judged.dances.length(), "dance slot", "dance slots")}",
    "Dance slots being used: \{judged.dances.map(d => d.slot.to_string()).join(", ")}",
  ]
  let majority = judged.judges / 2 + 1
  let dances = judged.dances.map(d => {
    let steps = [
      "Starting single dance placement calculation (Rules 5-8)",
      "Found \{counted(d.marks.length(), "competitor", "competitors")} with marks",
      "Majority required: \{counted(majority, "mark", "marks")}",
    ]
    ignore(runoff_places({ steps, name, }, d.marks, majority))
    steps.push("Final single dance rankings determined")
    (d.name, steps)
  })
  let steps = [
    "Identified \{counted(results.length(), "finalist", "finalists")} with complete results",
  ]
  if !results.is_empty() {
    steps.push("Starting multi-dance compilation (Rules 9-11)")
    steps.push(
      "Processing \{counted(results.length(), "finalist", "finalists")} across \{counted(judged.dances.length(), "dance", "dances")}",
    )
    let story = { steps, name, }
    let overall = judged.compiling(story~).overall().to_array()
    overall.stable_sort_by((a, b) => a.1.compare(b.1))
    steps.push("Final multi-dance rankings:")
    for x in overall {
      steps.push("\{name(x.0)}: \{x.1}")
    }
  }
  {
    contest: scored.contest(dance, part, skating=true),
    setup,
    dances,
    compilation: steps,
    placed: results.length(),
  }
}

///|
/// What tells the parts of a competition apart, if it's split.
fn Site::part_of(self : Site, dance : Int64) -> String? raise {
  self.db
  .value(
    "SELECT name FROM multi_levels WHERE dance_id = ? ORDER BY id LIMIT 1",
    [Integer(dance)],
  )
  .text()
}

///|
/// How places were worked out, for a competition that has them. It asks again, by POST, when a score is saved.
fn Site::skating_page(self : Site, page : Page, id : Int64) -> Answer raise {
  let dance : @rows.Dance = find(self.db, id)
  if !dance.semi_finals {
    return self.no_calculations()
  }
  let part = self.part_of(id)
  let updated = self.db.value("SELECT max(updated_at) FROM scores", [])
  page
  .showing(
    skating_page(
      self,
      page,
      dance,
      part,
      updated.text().map(t => "\{t[:19]} UTC"),
      skating_content(self, self.event(), self.calculations(dance, part)),
    ),
  )
  .answer(self)
}

///|
fn Site::no_calculations(self : Site) -> Answer {
  self.redirect(
    self.scores_path("multis", false),
    notice="This dance does not use skating system calculations.",
  )
}

///|
fn Site::skating_again(self : Site, id : Int64) -> Answer raise {
  let dance : @rows.Dance = find(self.db, id)
  if !dance.semi_finals {
    return self.no_calculations()
  }
  let update : Broadcast = {
    stream: "",
    action: "replace",
    target: "skating-content",
    content: skating_content(
      self,
      self.event(),
      self.calculations(dance, self.part_of(id)),
    ),
  }
  { response: update.response(), broadcasts: [], }
}
