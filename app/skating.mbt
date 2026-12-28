// The skating system: how judges' marks for each dance of a competition become places in it, and those
// become places overall. A place that couples share is halfway between those it takes up.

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
}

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
fn Placing::put(self : Placing, couples : Array[Int64]) -> Unit {
  let n = couples.length()
  for id in couples {
    self.places[id] = self.next.to_double() + (n - 1).to_double() / 2.0
    self.marks.remove(id)
  }
  self.next += n
}

///|
/// Who has `place` or better from most judges (rules 5 to 8). Of those, more such marks are better, then
/// a lower sum of them, and then the same for the next place.
fn Placing::runoff(
  self : Placing,
  couples : Array[Int64],
  place : Int64,
) -> Unit {
  let good = id => self.marks.get(id).unwrap_or([]).filter(m => m <= place)
  let most = couples
    .map(id => (id, good(id).length()))
    .filter(x => x.1 >= self.majority)
  for group in alike(most).rev() {
    if group.length() == 1 {
      self.put(group)
      continue
    }
    let sums = group.map(id => (id, good(id).fold(init=0L, (a, b) => a + b)))
    for tied in alike(sums) {
      if tied.length() > 1 && place < self.last {
        self.runoff(tied, place + 1)
      } else {
        self.put(tied)
      }
    }
  }
}

///|
/// `Heat.rank_placement`: each couple's place, by their marks.
fn places(
  marks : Map[Int64, Array[Int64]],
  majority : Int32,
  first? : Int64 = 1,
  last? : Int64,
) -> Map[Int64, Double] {
  let last = match last {
    Some(last) => last
    None =>
      marks
      .values()
      .flat_map(list => list.iter())
      .maximum()
      .unwrap_or(0)
  }
  let placing : Placing = {
    marks: marks.copy(),
    majority,
    last,
    places: Map([]),
    next: 1,
  }
  for place = first; place <= last && !placing.marks.is_empty(); {
    placing.runoff(placing.marks.keys().to_array(), place)
    continue place + 1
  }
  placing.places
}

///|
/// What a competition comes to: each couple's places in its dances, and all their marks in them.
priv struct Compiling {
  places : Map[Int64, Array[Double]]
  marks : Map[Int64, Array[Int64]]
  majority : Int32
}

///|
/// Puts couples with the same sum in order, those who can't be told apart together (rules 10 and 11).
/// `last`: the last place that's theirs.
fn Compiling::order(
  self : Compiling,
  couples : Array[Int64],
  place : Int32,
  last : Int32,
) -> Array[Array[Int64]] {
  let counts = alike(
    couples.map(id => {
      let list = self.places.get(id).unwrap_or([])
      (id, list.filter(p => p <= place.to_double()).length())
    }),
  )
  guard counts.last() is Some(top) else { return [] }
  let first = if top.length() == 1 {
    [top]
  } else if place < last {
    self.order(top, if counts.length() == 1 { place + 1 } else { place }, last)
  } else {
    // Between these, by all their marks as if for one dance.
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
      Some(id) => [[id]]
      None => [top]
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
  let overall = Map([])
  let mut before = 0
  for group in alike(sums) {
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
