///|
/// Whoever comes, everybody has one seat, and no table has too many, is where another is, or has its
/// number.
test "seating keeps to the rules" {
  let mut seed = 7
  let random = (n : Int32) => {
    seed = (seed * 1103 + 12345) % 1_000_003
    seed % n
  }
  for round in 0..<6000 {
    let size = [1, 2, 3, 4, 8, 10, 12][random(7)]
    let studios = random(12)
    let guests : Array[@seating.Guest] = []
    // Studio 0 is the event staff.
    for studio in 0..<=studios {
      let most = [3, 6, 40][random(3)]
      for _ in 0..<random(most) {
        guests.push({
          id: guests.length().to_int64(),
          studio: studio.to_int64(),
        })
      }
    }
    let pairs = Array::makei(random(5), _ => {
      (random(studios + 1).to_int64(), random(studios + 1).to_int64())
    }).filter(p => p.0 != 0 && p.1 != 0)
    let taken : Array[@seating.Spot] = Array::makei(random(6), i => {
      row: random(4),
      col: i,
    })
    let numbers = Array::makei(random(6), i => (i * 3 + 1).to_int64())
    let pack = round % 2 == 0
    let tables = @seating.seat(guests, pairs, size, taken, numbers, pack~)
    let what = "round \{round}, tables of \{size}, pack: \{pack}"
    let seated : Map[Int64, Unit] = Map([])
    let at_tables : Map[Int64, Int32] = Map([])
    let spots = Map::from_iter(taken.iter().map(s => (s, ())))
    let used = Map::from_iter(numbers.iter().map(n => (n, ())))
    for table in tables {
      assert_true(
        table.guests.length() > 0 && table.guests.length() <= size,
        msg=what,
      )
      for guest in table.guests {
        assert_false(seated.contains(guest.id), msg=what)
        seated[guest.id] = ()
      }
      assert_true(
        table.spot.row >= 0 && table.spot.col >= 0 && table.spot.col < 8,
        msg=what,
      )
      assert_false(spots.contains(table.spot), msg=what)
      spots[table.spot] = ()
      assert_false(used.contains(table.number), msg=what)
      used[table.number] = ()
      let staff = table.guests.iter().filter(g => g.studio == 0).count()
      assert_true(staff == 0 || staff == table.guests.length(), msg=what)
      let here = table.guests.map(g => g.studio)
      here.sort()
      here.dedup()
      for studio in here {
        at_tables[studio] = at_tables.get(studio).unwrap_or(0) + 1
      }
    }
    assert_eq(seated.length(), guests.length(), msg=what)
    // A studio by itself isn't split if it needn't be: when packing, if there are no more than three.
    for studio, count in at_tables {
      let people = guests.iter().filter(g => g.studio == studio).count()
      let paired = pairs.iter().any(p => p.0 == studio || p.1 == studio)
      if studio != 0 && !paired && people <= size && (!pack || people <= 3) {
        assert_eq(count, 1, msg="\{what}, studio \{studio}")
      }
    }
  }
}
