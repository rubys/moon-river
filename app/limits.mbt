///|
/// Someone with more heats of a dance than its limit.
priv struct Over {
  person : OnFloor
  dance : @rows.Dance
  limit : Int64
}

///|
fn Over::excess(self : Over) -> Int64 {
  self.person.total() - self.limit
}

///|
/// The limit of each dance, and who's over one.
priv struct LimitsPage {
  /// For dances that have none of their own.
  usual : Int64?
  dances : Array[(@rows.Dance, Int64?)]
  over : Array[Over]
  /// Whether any dance has one of its own.
  own : Bool
  /// Whether closed and open are counted apart.
  by_category : Bool
}

///|
/// How many different names there are.
fn LimitsPage::people(self : LimitsPage) -> Int32 {
  let names : Map[String, Unit] = Map([])
  for o in self.over {
    names[o.person.name] = ()
  }
  names.length()
}

///|
fn Site::limits(self : Site, page : Page) -> Page raise {
  let event = self.event()
  let dances : Array[@rows.Dance] = @rows.select(self.db, "ORDER BY name", [])
  let dances = dances.map(d => (d, limit_for(event, d)))
  let over : Array[Over] = []
  for listed in dances {
    if listed is (dance, Some(limit)) {
      for person in self.floor_counts(event, dance.id) {
        if person.total() > limit {
          over.push({ person, dance, limit, })
        }
      }
    }
  }
  // Those furthest over first.
  over.sort_by((a, b) => {
    let by = [
      b.excess().compare(a.excess()),
      b.person.total().compare(a.person.total()),
      a.person.name.lexical_compare(b.person.name),
      a.dance.name.lexical_compare(b.dance.name),
      a.person.category.lexical_compare(b.person.category),
      a.person.id.compare(b.person.id),
      a.dance.id.compare(b.dance.id),
    ]
    by.iter().find_first(n => n != 0).unwrap_or(0)
  })
  page.showing(
    limits_page(self, page, {
      usual: event.dance_limit,
      dances,
      over,
      own: dances.iter().any(d => d.0.limit is Some(_)),
      by_category: event.heat_range_cat != Some(1) &&
      event.include_open &&
      event.include_closed,
    }),
  )
}
