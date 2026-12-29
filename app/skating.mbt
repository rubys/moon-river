// The skating system: how judges' marks for each dance of a competition become places in it, and those
// become places overall. A place that couples share is halfway between those it takes up.

///|
/// Those with as much as each other together, the least first.
fn[K : Compare] alike(list : Array[(Int64, K)]) -> Array[Array[Int64]] {
  let groups : Array[(K, Array[Int64])] = []
  list.stable_sort_by((a, b) => a.1.compare(b.1))
  for x in list {
    match groups.last() {
      Some(group) if group.0 == x.1 => group.1.push(x.0)
      _ => groups.push((x.1, [x.0]))
    }
  }
  groups.map(group => group.1)
}

///|
/// `Heat.rank_placement` (rules 5 to 8): each couple's place in a dance, by their marks, looking at places
/// `first` to `last`. That's after everyone who's ahead of them, sharing with those who are level.
/// Whoever doesn't have `last` or better from most judges has no place. `@placing.compare` is proved.
fn places(
  marks : Map[Int64, Array[Int64]],
  majority : Int32,
  first~ : Int64 = 1,
  last? : Int64,
) -> Map[Int64, Double] {
  let last = match last {
    Some(last) => last
    None => marks.values().flat_map(list => list.iter()).maximum().unwrap_or(0)
  }
  let couples = marks
    .to_array()
    .filter(x => x.1.filter(m => m <= last).length() >= majority)
    .map(x => (x.0, FixedArray::from_array(x.1.map(m => m.to_int())[:])))
  let places = Map([])
  for one in couples {
    let mut ahead = 0
    let mut level = 0
    for other in couples {
      let order = @placing.compare(
        one.1,
        other.1,
        majority,
        first.to_int(),
        last.to_int(),
      )
      if order > 0 {
        ahead += 1
      } else if order == 0 {
        level += 1
      }
    }
    places[one.0] = ahead.to_double() + (level + 1).to_double() / 2.0
  }
  places
}

///|
/// What a competition comes to: each couple's places in its dances, and all their marks in them.
priv struct Compiling {
  places : Map[Int64, Array[Double]]
  marks : Map[Int64, Array[Int64]]
  majority : Int32
  /// For who wants to know why.
  story : Story?
}

///|
fn Compiling::tell(self : Compiling, step : (Story) -> String) -> Unit {
  if self.story is Some(story) {
    story.tell(step(story))
  }
}

///|
/// Puts couples with the same sum in order, those who can't be told apart together (rules 10 and 11).
/// `last`: the last place that's theirs. `again`: these are what's left of a tie that's being told of.
fn Compiling::order(
  self : Compiling,
  couples : Array[Int64],
  place : Int32,
  last : Int32,
  again~ : Bool = false,
) -> Array[Array[Int64]] {
  if !again {
    self.tell(s => {
      "Rule 10: Breaking tie between \{s.names(couples)} at place \{place}"
    })
  }
  let good = id => {
    let list = self.places.get(id).unwrap_or([])
    list.filter(p => p <= place.to_double()).length()
  }
  let counts = alike(couples.map(id => (id, good(id))))
  for group in counts.rev() {
    self.tell(s => {
      "\{counted(good(group[0]), "mark", "marks")} at place \{place} or better: \{s.names(group)}"
    })
  }
  guard counts.last() is Some(top) else { return [] }
  let first = if top.length() == 1 {
    self.tell(s => "Winner: \{s.names(top)} (most marks at place \{place})")
    [top]
  } else if place < last {
    self.tell(_ => "Continuing tie-break at next place level")
    self.order(
      top,
      if counts.length() == 1 {
        place + 1
      } else {
        place
      },
      last,
      again=true,
    )
  } else {
    // Between these, by all their marks as if for one dance.
    self.tell(s => "Rule 11: Head-to-head comparison needed for \{s.names(top)}")
    let marks = Map([])
    for id in top {
      if self.marks.get(id) is Some(list) {
        marks[id] = list
      }
    }
    let place = place.to_int64()
    let best = places(
      marks,
      self.majority,
      first=place - top.length().to_int64() + 1,
      last=place,
    )
    match top.iter().find_first(id => best.get(id) == Some(1.0)) {
      Some(id) => {
        self.tell(s => "Head-to-head winner: \{s.names([id])}")
        [[id]]
      }
      None => {
        self.tell(_ => "Unbreakable tie - all tied at this position")
        [top]
      }
    }
  }
  let rest = couples.filter(id => !first.any(group => group.contains(id)))
  if rest.is_empty() {
    first
  } else {
    [..first, ..self.order(rest, place + 1, last)]
  }
}

///|
/// `Heat.rank_summaries`: each couple's place overall. The lowest sum of places wins (rule 9).
fn Compiling::overall(self : Compiling) -> Map[Int64, Int32] {
  let sums = self.places
    .to_array()
    .map(x => (x.0, x.1.fold(init=0.0, (a, b) => a + b)))
  let groups = alike(sums)
  self.tell(_ => "Rule 9: Initial ranking by sum of placements:")
  let sum = Map::from_iter(sums.iter())
  for group in groups {
    self.tell(s => {
      "Sum \{number_text(sum.get(group[0]).unwrap_or(0))}: \{s.names(group)}"
    })
  }
  let overall = Map([])
  let mut before = 0
  for group in groups {
    let ordered = if group.length() == 1 {
      [group]
    } else {
      self.order(group, before + 1, before + group.length())
    }
    for tied in ordered {
      for id in tied {
        overall[id] = before + 1
      }
      before += tied.length()
    }
  }
  overall
}
