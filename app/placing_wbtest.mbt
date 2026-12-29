///|
fn below(rs : @quickcheck.RandomState, n : Int32) -> Int32 {
  (rs.next_positive_int() % n).abs()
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
      { steps: [], name: id => "#\{id}", },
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
