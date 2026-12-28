///|
/// The tables as they're printed: by number, and by studio.

///|
/// What's not as it should be at an option's tables, or the main ones.
priv struct TableIssues {
  title : String
  issues : Array[TableIssue]
}

///|
priv enum TableIssue {
  /// A studio whose tables aren't next to each other, and their numbers.
  Apart(String, String)
  /// Two studios that are paired, and how far their tables are from each other's.
  Far(String, String, String)
}

///|
/// An option's tables, or the main ones, on the printed list.
priv struct TablesListed {
  title : String
  option : @rows.Billable?
  tables : Array[Laid]
  waiting : Array[Diner]
  issues : Array[TableIssue]
}

///|
/// The options that have tables, in order, after the main ones if there are any.
fn Site::laid_out(self : Site) -> Array[TablesListed] raise {
  let options : Array[@rows.Billable] = @rows.select(
    self.db,
    "WHERE id IN (SELECT option_id FROM tables) ORDER BY \"order\", name",
    [],
  )
  let pairs = self.db
    .query(
      "SELECT a.id, a.name, b.id, b.name FROM studio_pairs p JOIN studios a ON a.id = studio1_id JOIN studios b ON b.id = studio2_id ORDER BY p.id",
      [],
    )
    .map(r => {
      (
        (r[0].int().unwrap_or(0), r[1].text().unwrap_or("")),
        (r[2].int().unwrap_or(0), r[3].text().unwrap_or("")),
      )
    })
  let all = []
  for option in [None, ..options.map(o => Some(o))] {
    let tables = self.laid(option, order="number, id")
    if !tables.is_empty() {
      all.push({
        title: option.map(o => o.name).unwrap_or("Main Event"),
        option,
        tables,
        waiting: self.without_table(option, staff=true),
        issues: table_issues(tables, pairs),
      })
    }
  }
  all
}

///|
/// How many steps along the rows and columns it is from one table to another.
fn steps(a : (Int64, Int64), b : (Int64, Int64)) -> Int64 {
  (a.0 - b.0).abs() + (a.1 - b.1).abs()
}

///|
fn Laid::spot(self : Laid) -> (Int64, Int64)? {
  match (self.table.row, self.table.col) {
    (Some(row), Some(col)) => Some((row, col))
    _ => None
  }
}

///|
/// The studios whose tables are apart, and the pairs of studios that aren't next to each other.
fn table_issues(
  tables : Array[Laid],
  pairs : Array[((Int64, String), (Int64, String))],
) -> Array[TableIssue] {
  // As they come when going through the tables, and at each the people, in order of id.
  let tables = tables.copy()
  tables.sort_by((a, b) => a.table.id.compare(b.table.id))
  let of : Map[Int64, (String, Array[Laid])] = Map([])
  for t in tables {
    let people = t.people.copy()
    people.sort_by((a, b) => a.seat.compare(b.seat))
    for group in by_studio(people) {
      let (_, at) = of.get_or_init(group[0].studio_id, () => {
        (group[0].studio, [])
      })
      at.push(t)
    }
  }
  let issues = []
  for studio, entry in of {
    let (name, at) = entry
    let numbers = at.map(t => t.table.number.unwrap_or(0))
    numbers.sort()
    let apart = match at.filter_map(t => t.spot()) {
      // With no floor plan, tables are next to each other by number.
      [] => numbers.iter().zip(numbers[1:].iter()).any(p => p.1 != p.0 + 1)
      [_] => false
      spots => !connected(spots) && !around_shared(studio, spots, at)
    }
    if apart {
      issues.push(Apart(name, numbers.map(n => n.to_string()).join(", ")))
    }
  }
  for pair in pairs {
    let ((a, a_name), (b, b_name)) = pair
    guard (of.get(a), of.get(b)) is (Some((_, one)), Some((_, two))) else {
      continue
    }
    let mut near : Int64? = None
    for s in one.filter_map(t => t.spot()) {
      for t in two.filter_map(t => t.spot()) {
        let n = steps(s, t)
        if near.map(m => n < m).unwrap_or(true) {
          near = Some(n)
        }
      }
    }
    if !(near is Some(0 | 1)) {
      issues.push(
        Far(a_name, b_name, near.map(n => n.to_string()).unwrap_or("N/A")),
      )
    }
  }
  issues
}

///|
/// Whether one can go from any of the places to any other by single steps between them.
fn connected(spots : Array[(Int64, Int64)]) -> Bool {
  let reached = [spots[0]]
  for i = 0; i < reached.length(); i = i + 1 {
    for s in spots {
      if !reached.contains(s) && steps(reached[i], s) == 1 {
        reached.push(s)
      }
    }
  }
  spots.iter().all(s => reached.contains(s))
}

///|
/// Whether each of a studio's tables is next to one that it shares with another studio.
fn around_shared(
  studio : Int64,
  spots : Array[(Int64, Int64)],
  tables : Array[Laid],
) -> Bool {
  // The event's staff don't count as one.
  let shared = tables.filter(t => {
    studio != 0 &&
    t.people.iter().any(p => p.studio_id != studio && p.studio_id != 0)
  })
  let shared = shared.filter_map(t => t.spot())
  spots.iter().all(s => shared.iter().any(t => steps(s, t) == 1))
}

///|
/// The list of tables, with who's at them.
fn Site::tables_list(self : Site, page : Page) -> Page raise {
  let event = self.event()
  { ..page, bare: true, font_size: Some(event.font_size), }.showing(
    tables_list(self, event, self.laid_out()),
  )
}

///|
/// A studio, and its people at each table.
priv struct StudioSeats {
  name : String
  tables : Array[(Laid, Array[Diner])]
}

///|
fn seats_by_studio(tables : Array[Laid]) -> Array[StudioSeats] {
  let studios : Map[Int64, StudioSeats] = Map([])
  for t in tables {
    for people in by_studio(t.people) {
      studios.get_or_init(people[0].studio_id, () => {
        name: people[0].studio,
        tables: [],
      }).tables.push((t, people))
    }
  }
  let list = studios.values().collect()
  list.sort_by((a, b) => a.name.lexical_compare(b.name))
  list
}

///|
/// The tables by studio, with a summary of the studios at each.
fn Site::tables_by_studio(self : Site, page : Page) -> Page raise {
  let event = self.event()
  { ..page, bare: true, font_size: Some(event.font_size), }.showing(
    tables_by_studio(event, self.laid_out()),
  )
}
