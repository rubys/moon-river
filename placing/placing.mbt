// The skating system for one dance: who's ahead of whom, by the judges' marks. What it promises is in
// placing.mbtp, and `bin/prove` checks it.

///|
/// How many marks are a place or better, and their sum.
priv struct Tally {
  count : Int32
  total : Int32
}

///|
fn tally(
  marks : FixedArray[Int32],
  place : Int32,
) -> Tally where {
  proof_ensure: result => tallied(marks, place, result),
} {
  for i = 0, count = 0, sum = 0; i < marks.length(); {
    if marks[i] <= place {
      continue i + 1, count + 1, sum + marks[i]
    } else {
      continue i + 1, count, sum
    }
  } nobreak {
    { count, total: sum, }
  } where {
    proof_invariant: 0 <= i,
    proof_invariant: i <= marks.length(),
    proof_invariant: count == good(marks, place, i),
    proof_invariant: sum == total(marks, place, i),
    proof_yield: result => tallied(marks, place, result),
  }
}

///|
/// Which of two couples is ahead: -1 for the first, 1 for the second, 0 if nothing tells them apart.
/// `first` and `last` are the places to look at.
pub fn compare(
  a : FixedArray[Int32],
  b : FixedArray[Int32],
  majority : Int32,
  first : Int32,
  last : Int32,
) -> Int32 where {
  proof_ensure: result => compared(a, b, majority, first, last, result),
} {
  let after = last + 1
  for place = first; place < after; {
    let one = tally(a, place)
    let other = tally(b, place)
    if one.count < majority && other.count < majority {
      continue place + 1
    } else if one.count > other.count {
      break -1
    } else if one.count < other.count {
      break 1
    } else if one.total < other.total {
      break -1
    } else if one.total > other.total {
      proof_assert better(b, a, majority, place)
      proof_assert level_until(b, a, majority, first, place)
      break 1
    } else {
      continue place + 1
    }
  } nobreak {
    0
  } where {
    proof_invariant: first <= place,
    proof_invariant: level_until(a, b, majority, first, place),
    proof_yield: result => compared(a, b, majority, first, last, result),
  }
}
