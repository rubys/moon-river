///|
fn below(rs : @quickcheck.RandomState, n : Int32) -> Int32 {
  (rs.next_positive_int() % n).abs()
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
/// Places by the rulebook's own procedure, as showcase works them out: a second opinion on `places`.
fn runoff_places(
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
  }
  for place = first; place <= last && !placing.marks.is_empty(); {
    placing.runoff(placing.marks.keys().to_array(), place)
    continue place + 1
  }
  placing.places
}

///|
test "places are what the rulebook's procedure gives" {
  let rs = @quickcheck.RandomState::new()
  let mut shared = 0
  let mut unplaced = 0
  for _ in 0..<20000 {
    let judges = 1 + below(rs, 7)
    let couples = 1 + below(rs, 8)
    let missing = below(rs, 4) == 0
    let marks : Map[Int64, Array[Int64]] = Map([])
    for c in 0..<couples {
      let list = Array::makei(judges, _ => 1L + below(rs, couples).to_int64())
      if missing && below(rs, 3) == 0 {
        ignore(list.pop())
      }
      marks[c.to_int64()] = list
    }
    let majority = judges / 2 + 1
    let last = 1 + below(rs, couples)
    let first = 1 + below(rs, last)
    let old = runoff_places(
      marks,
      majority,
      first=first.to_int64(),
      last=last.to_int64(),
    )
    let new = places(
      marks,
      majority,
      first=first.to_int64(),
      last=last.to_int64(),
    )
    if old.length() < couples {
      unplaced += 1
    }
    if old.values().any(p => p != p.floor()) {
      shared += 1
    }
    let same = old.length() == new.length() &&
      old.iter().all(x => new.get(x.0) == Some(x.1))
    if !same {
      debug_inspect((marks, majority, first, last, old, new), content="")
    }
    assert_true(same)
  }
  // enough of the unusual cases
  assert_true(shared > 1000 && unplaced > 1000)
}
