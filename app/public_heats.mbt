// The heats, for anyone to see: on a phone, searched by name, and following the heat on the floor.

///|
/// "Closed Waltz", "Solo Tango / Rumba". Open and closed heats that are danced together are neither.
fn Program::called(self : Program, first : Couple) -> String {
  let dance = id => self.agenda.dances.get(id)
  let name = id => dance(id).map(d => d.name).unwrap_or("")
  let kind = first.heat.category.unwrap_or("")
  let together = self.event.heat_range_cat == Some(1) &&
    kind is ("Open" | "Closed") &&
    dance(first.heat.dance_id) is Some(d) &&
    d.open_category_id == d.closed_category_id
  let also = match first.solo.bind(s => s.combo_dance_id) {
    Some(id) if first.is_solo() => " / \{name(id)}"
    _ => ""
  }
  "\{if together { "" } else { "\{kind} " }}\{name(first.heat.dance_id)}\{also}"
}

///|
/// Which ballroom a couple is in, if there's more than one.
fn Program::room(self : Program, c : Couple) -> String {
  match self.rooms.get(c.heat.id) {
    Some(room) => room
    None => c.heat.ballroom.unwrap_or("")
  }
}

///|
/// Those of a heat that aren't scratched, by ballroom and then back number.
fn Program::by_room(self : Program, couples : Array[Couple]) -> Array[Couple] {
  let list = couples.filter(c => c.number() > 0)
  list.sort_by((a, b) => {
    match self.room(a).lexical_compare(self.room(b)) {
      0 =>
        (a.lead.back.unwrap_or(0), a.heat.id).compare(
          (b.lead.back.unwrap_or(0), b.heat.id),
        )
      n => n
    }
  })
  list
}

///|
/// Everyone in it: "Ann Jones - Bob Smith", and the others in a formation.
fn Couple::everyone(self : Couple, event : @rows.Event) -> String {
  let (one, two) = if event.column_order == 1 || is_student(self.lead) {
    (self.lead, self.follow)
  } else {
    (self.follow, self.lead)
  }
  let name = (p : @rows.Person) => {
    if p.id == 0 {
      ""
    } else {
      display_name(p.name)
    }
  }
  let names = [name(one), name(two)]
  for m in self.formation {
    if m.0.on_floor {
      names.push(display_name(m.1.name))
    }
  }
  names.join(" - ")
}

///|
fn Site::public_heats(
  self : Site,
  page : Page,
  search : String?,
) -> Page raise {
  let program = self.program()
  let heats : Array[(Double, Array[Couple])] = []
  for c in program.heats {
    let number = c.number().abs()
    match heats.last() {
      Some(last) if last.0 == number => last.1.push(c)
      _ if number != 0 => heats.push((number, [c]))
      _ => ()
    }
  }
  { ..page, bare: true, main: "mx-0", }.showing(
    heats_public(
      self,
      program,
      heats,
      self.current_heat(program.event),
      search.unwrap_or(""),
    ),
  )
}
