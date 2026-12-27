///|
/// Whatever is entered and however it's shuffled, everyone is in one heat of each thing they entered,
/// with nobody there twice or with someone to avoid, and within the event's limits.
test "heats keep to the rules" {
  let mut seed = 7
  let random = (n : Int32) => {
    seed = (seed * 1103 + 12345) % 1_000_003
    seed % n
  }
  let deal = (n : Int32) => {
    let order = Array::makei(n, i => i)
    for i = n - 1; i > 0; i = i - 1 {
      order.swap(i, random(i + 1))
    }
    order
  }
  for round in 0..<2000 {
    let how = ["L", "D", "R", "A", "B"][round % 5]
    // Someone in ten avoids another, who needn't say so too. Nobody is number 0, and partners many at once.
    let people : Array[@rows.Person] = Array::makei(12, i => {
      let exclude_id = if i > 0 && random(10) == 0 {
        Some(random(11).to_int64() + 1)
      } else {
        None
      }
      { ..@rows.Row::blank(), id: i.to_int64(), exclude_id, }
    })
    let most = [2, 3, 5]
    let limits : Limits = {
      level: random(4).to_int64(),
      age: random(4).to_int64(),
      size: id => most[id.unwrap_or(0).to_int()],
    }
    let pieces : Array[Piece] = Array::makei(random(40) + 1, i => {
      let lead = people[random(12)]
      let others = people.filter(p => p.id != lead.id)
      let follow = others[random(11)]
      let order = random(3)
      let solo = how != "B" && random(8) == 0
      let entry : @rows.Entry = {
        ..@rows.Row::blank(),
        id: i.to_int64(),
        lead_id: lead.id,
        follow_id: follow.id,
        level_id: random(6).to_int64(),
        age_id: random(6).to_int64(),
      }
      let kind = if solo { "Solo" } else { "Open" }
      let booking : Booking = {
        heat: { ..@rows.Row::blank(), id: i.to_int64(), category: Some(kind), },
        entry,
        lead,
        follow,
        dance: { ..@rows.Row::blank(), order: Some(order.to_int64()), },
        solo: None,
        pro: false,
        category: Some(random(3).to_int64()),
        order: order.to_double(),
      }
      {
        heats: [booking],
        block: how == "B",
        order: order.to_double(),
        kind: if solo {
          2
        } else {
          1
        },
        rank: 0,
      }
    })
    sort_members(pieces, true)
    let groups = rounds(pieces, how, limits, deal)
    let ids = groups
      .iter()
      .flat_map(g => g.pieces.iter().map(p => p.first().heat.id))
      .to_array()
    ids.sort()
    assert_eq(ids, Array::makei(pieces.length(), i => i.to_int64()))
    for group in groups {
      assert_true(group.size() <= (limits.size)(group.category()))
      for i, a in group.pieces {
        for b in group.pieces[i + 1:] {
          let (x, y) = (a.first(), b.first())
          assert_true(!x.clashes(y))
          assert_true(x.category == y.category && a.order == b.order)
          assert_true(!a.is_solo() && !b.is_solo())
          assert_true(
            (x.entry.level_id - y.entry.level_id).abs() <= limits.level &&
            (x.entry.age_id - y.entry.age_id).abs() <= limits.age,
          )
        }
      }
    }
  }
}
