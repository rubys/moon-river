///|
/// Cities, and where d3-geo 3 puts them with the numbers in showcase's utils/mapper.
test "places land where d3 puts them" {
  let cities = [
    ("us", "New York", 40.71, -74.01, 795, 177),
    ("us", "Seattle", 47.61, -122.33, 159, 37),
    ("us", "Honolulu", 21.31, -157.86, 298, 451),
    ("us", "Edmonton", 53.55, -113.49, 238, -4),
    ("eu", "Kyiv", 50.45, 30.52, 593, 268),
    ("eu", "Lisbon", 38.72, -9.14, 99, 399),
    ("au", "Sydney", -33.87, 151.21, 535, 373),
    ("au", "Perth", -31.95, 115.86, 151, 343),
    ("jp", "Tokyo", 35.68, 139.69, 517, 255),
    ("jp", "Sapporo", 43.06, 141.35, 535, 126),
  ]
  let places = cities.map(c => {
    (
      { key: c.1, name: c.1, at: Some((c.2, c.3)), locale: None, logo: None, } :
      Place)
  })
  let dots = on_maps(places)
  for city in cities {
    for map in dots {
      let here = map.1.filter(dot => dot.place.key == city.1)
      if map.0 == city.0 {
        assert_true(here is [dot] && dot.x == city.4 && dot.y == city.5)
      } else {
        assert_true(here.is_empty())
      }
    }
  }
}

///|
test "columns are filled from the first, and differ by one at most" {
  let shown = n => {
    in_columns(Array::makei(n, i => i), 4).map(row => {
      row.map(x => x.map(x => x.to_string()).unwrap_or("-")).join(" ")
    })
  }
  assert_true(shown(6) == ["0 2 4 5", "1 3 - -"])
  assert_true(shown(8) == ["0 2 4 6", "1 3 5 7"])
  assert_true(shown(3) == ["0 1 2 -"])
  assert_true(shown(0).is_empty())
}
