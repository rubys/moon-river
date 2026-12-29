///|
/// Places overall, for couples with these places in each dance.
fn overall(list : Array[(Int64, Array[Double])]) -> Array[(Int64, Int32)] {
  let compiling : Compiling = {
    places: Map::from_iter(list.iter()),
    marks: Map([]),
    majority: 3,
    story: None,
  }
  let places = compiling.overall().to_array()
  places.sort_by((a, b) => a.0.compare(b.0))
  places
}

///|
test "most of the judges decide a dance" {
  let marks : Map[Int64, Array[Int64]] = {
    1: [1, 1, 3],
    2: [2, 3, 1],
    3: [3, 2, 2],
  }
  // 2 and 3 both have two marks of second or better, and 2's are lower
  assert_true(places(marks, 2).get(1) == Some(1.0))
  assert_true(places(marks, 2).get(2) == Some(2.0))
  assert_true(places(marks, 2).get(3) == Some(3.0))
  // the same marks share a place
  let marks : Map[Int64, Array[Int64]] = { 1: [1, 2, 1], 2: [2, 1, 1] }
  assert_true(places(marks, 2).get(1) == Some(1.5))
  assert_true(places(marks, 2).get(2) == Some(1.5))
}

///|
test "a shared place can be part of a tie" {
  let places = overall([
    (101, [1.0, 1.0, 1.0]),
    (102, [2.5, 1.0, 7.5]),
    (103, [7.0, 2.0, 2.0]),
  ])
  assert_true(places == [(101, 1), (102, 3), (103, 2)])
}

///|
test "a tie that can't be broken between some of those who are tied" {
  let places = overall([
    (100, [1.5, 4.5]),
    (112, [1.5, 2.0]),
    (114, [4.0, 4.5]),
    (170, [4.0, 2.0]),
    (181, [4.0, 2.0]),
  ])
  assert_true(places == [(100, 4), (112, 1), (114, 5), (170, 2), (181, 2)])
}
