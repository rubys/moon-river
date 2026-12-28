// Invoices: for studios, for their students, and for instructors.

///|
/// An amount, or a count, in halves: of a cent, or of an entry. Two students who dance together may
/// each pay for half of it.
type Halves = Int64

///|
fn halves(amount : @db.Money?) -> Halves {
  amount.map(a => a.cents * 2).unwrap_or(0)
}

///|
/// To the nearest cent.
fn cents(amount : Halves) -> @db.Money {
  { cents: if amount < 0 { (amount - 1) / 2 } else { (amount + 1) / 2 }, }
}

///|
fn count_text(count : Halves) -> String {
  if count % 2 == 0 {
    (count / 2).to_string()
  } else {
    "\{count / 2}.5"
  }
}

///|
/// Who an invoice is for.
priv enum Audience {
  WholeStudio
  /// A page for each of a studio's students.
  Students
  /// One person, for what they dance and what those they pay for do.
  Dancer(@rows.Person)
  /// One professional, for what they dance with others.
  Instructor(@rows.Person)
}

///|
fn Audience::person(self : Audience) -> @rows.Person? {
  match self {
    Dancer(person) | Instructor(person) => Some(person)
    _ => None
  }
}

///|
/// Whether it's a page for each student, with their own prices.
fn Audience::by_student(self : Audience) -> Bool {
  match self {
    Students => true
    Dancer(person) => is_student(person)
    _ => false
  }
}

///|
/// An entry with its heats that aren't scratched.
priv struct Billed {
  entry : @rows.Entry
  lead : @rows.Person
  follow : @rows.Person
  heats : Array[Couple]
}

///|
fn Billed::people(self : Billed) -> Array[Int64] {
  let list = [self.lead.id, self.follow.id]
  if self.entry.instructor_id is Some(id) {
    list.push(id)
  }
  list
}

///|
fn Billed::professional(self : Billed) -> Bool {
  is_professional(self.lead) && is_professional(self.follow)
}

///|
fn Billed::amateur(self : Billed) -> Bool {
  is_student(self.lead) && is_student(self.follow)
}

///|
/// What every invoice needs, read once.
priv struct Ledger {
  site : Site
  event : @rows.Event
  agenda : Agenda
  people : Array[@rows.Person]
  by_id : Map[Int64, @rows.Person]
  studios : Map[Int64, @rows.Studio]
  entries : Array[Billed]
  billables : Map[Int64, @rows.Billable]
  /// What each person chose that isn't in their package.
  chosen : Map[Int64, Array[@rows.Billable]]
  /// Categories and dances with prices of their own, by name.
  own_prices : Array[(String, Halves)]
  by_age : Map[Int64, @rows.AgeCost]
  /// Amateur couples who share a package: the follower's partner. `paired`: anyone in one.
  couples : Map[Int64, Int64]
  paired : Map[Int64, Unit]
}

///|
fn Site::ledger(self : Site) -> Ledger raise {
  let event = self.event()
  let people : Array[@rows.Person] = @rows.select(self.db, "ORDER BY id", [])
  let by_id = by(people, p => p.id)
  let studios : Array[@rows.Studio] = @rows.select(self.db, "ORDER BY name", [])
  let billables : Array[@rows.Billable] = @rows.select(self.db, "", [])
  let billables = by(billables, b => b.id)
  let (heats, _) = couples(self.db, "ifnull(number, 0) >= 0", [])
  let danced : Map[Int64, Array[Couple]] = Map([])
  for c in heats {
    danced.get_or_init(c.entry.id, () => []).push(c)
  }
  let entries : Array[@rows.Entry] = @rows.select(self.db, "ORDER BY id", [])
  let included : Map[(Int64, Int64), Unit] = Map([])
  for
    r in self.db.query("SELECT package_id, option_id FROM package_includes", []) {
    if r is [Integer(package_), Integer(option), ..] {
      included[(package_, option)] = ()
    }
  }
  let chosen : Map[Int64, Array[@rows.Billable]] = Map([])
  for
    r in self.db.query(
      "SELECT person_id, option_id FROM person_options ORDER BY id",
      [],
    ) {
    if r is [Integer(id), Integer(option), ..] &&
      by_id.get(id) is Some(person) &&
      billables.get(option) is Some(billable) {
      let has = person.package_id
        .map(package_ => included.contains((package_, option)))
        .unwrap_or(false)
      if !has {
        chosen.get_or_init(id, () => []).push(billable)
      }
    }
  }
  let own : Map[String, Halves] = Map([])
  for
    r in self.db.query(
      "SELECT name, cost_override FROM (SELECT 1 AS k, id, name, cost_override FROM categories UNION ALL SELECT 2, id, name, cost_override FROM dances) WHERE cost_override IS NOT NULL ORDER BY k, id",
      [],
    ) {
    own[r[0].text().unwrap_or("")] = halves(r[1].money())
  }
  let costs : Array[@rows.AgeCost] = if event.track_ages {
    @rows.select(self.db, "ORDER BY id", [])
  } else {
    []
  }
  // Those with a package for couples who dance with just one other who has.
  let pairs : Map[Int64, Int64] = Map([])
  for
    r in self.db.query(
      "WITH these AS (SELECT p.id FROM people p JOIN billables b ON b.id = p.package_id WHERE b.couples) SELECT follow_id, lead_id FROM entries WHERE lead_id IN (SELECT id FROM these) AND follow_id IN (SELECT id FROM these) ORDER BY id",
      [],
    ) {
    if r is [Integer(follow), Integer(lead), ..] {
      pairs[follow] = lead
    }
  }
  let times : Map[Int64, Int32] = Map([])
  for follow, lead in pairs {
    for id in [follow, lead] {
      times[id] = times.get(id).unwrap_or(0) + 1
    }
  }
  let paired = Map::from_iter(
    times.iter().filter(x => x.1 == 1).map(x => (x.0, ())),
  )
  {
    site: self,
    event,
    agenda: agenda(self.db),
    people,
    by_id,
    studios: by(studios, s => s.id),
    entries: entries.filter_map(entry => {
      match (by_id.get(entry.lead_id), by_id.get(entry.follow_id)) {
        (Some(lead), Some(follow)) =>
          Some({
            entry,
            lead,
            follow,
            heats: danced.get(entry.id).unwrap_or([]),
          })
        _ => None
      }
    }),
    billables,
    chosen,
    own_prices: own.iter().to_array(),
    by_age: by(costs, c => c.age_id),
    couples: Map::from_iter(
      pairs.iter().filter(x => paired.contains(x.0) && paired.contains(x.1)),
    ),
    paired,
  }
}

///|
fn Ledger::options(self : Ledger, person : Int64) -> Array[@rows.Billable] {
  self.chosen.get(person).unwrap_or([])
}

///|
fn Ledger::package_of(self : Ledger, person : @rows.Person) -> @rows.Billable? {
  person.package_id.bind(id => self.billables.get(id))
}

///|
/// What a heat costs, by the name of what sets its price.
priv struct Rates {
  heat : Halves
  solo : Halves
  multi : Halves
  own : Map[String, Halves]
}

///|
fn Rates::of(self : Rates, name : String) -> Halves {
  match self.own.get(name) {
    Some(price) => price
    None =>
      match name {
        "Closed" | "Open" => self.heat
        "Solo" => self.solo
        "Multi" => self.multi
        _ => 0
      }
  }
}

///|
/// The prices for a studio, or its students, and those for professionals dancing together.
fn Ledger::rates(
  self : Ledger,
  studio : @rows.Studio,
  by_student~ : Bool,
) -> Rates {
  let event = self.event
  let first = (prices : Array[@db.Money?]) => {
    halves(prices.iter().find_first(p => p is Some(_)).unwrap_or(None))
  }
  let student = (price : @db.Money?) => if by_student { price } else { None }
  {
    heat: first([
      student(studio.student_heat_cost),
      studio.heat_cost,
      event.heat_cost,
    ]),
    solo: first([
      student(studio.student_solo_cost),
      studio.solo_cost,
      event.solo_cost,
    ]),
    multi: first([
      student(studio.student_multi_cost),
      studio.multi_cost,
      event.multi_cost,
    ]),
    own: Map::from_iter(self.own_prices.iter()),
  }
}

///|
fn Ledger::professional_rates(self : Ledger) -> Rates {
  let own = Map::from_iter(self.own_prices.iter())
  // These are for any professionals' heat, whatever else is called that.
  for name in ["Closed", "Open", "Solo", "Multi"] {
    own.remove(name)
  }
  {
    heat: halves(self.event.pro_heat_cost),
    solo: halves(self.event.pro_solo_cost),
    multi: halves(self.event.pro_multi_cost),
    own,
  }
}

///|
/// The category that a heat is in, whichever part of it.
fn Ledger::category(self : Ledger, c : Couple) -> @rows.Category? {
  self.agenda
  .place(c.placed())
  .bind(p => self.agenda.categories.get(p.category))
}

///|
/// The name of what sets a heat's price: its dance, its category, or what kind it is.
fn Ledger::priced_as(self : Ledger, c : Couple) -> String {
  match self.agenda.dances.get(c.heat.dance_id) {
    Some(dance) if dance.cost_override is Some(_) => dance.name
    _ =>
      match self.category(c) {
        Some(category) if category.cost_override is Some(_) => category.name
        _ => c.heat.category.unwrap_or("")
      }
  }
}

///|
/// The price for a kind of heat, if the age has one of its own.
fn Ledger::age_price(self : Ledger, c : Couple) -> Halves? {
  let costs = self.by_age.get(c.entry.age_id)
  let price = match c.heat.category {
    Some("Solo") => costs.bind(x => x.solo_cost)
    Some("Multi") => costs.bind(x => x.multi_cost)
    _ => costs.bind(x => x.heat_cost)
  }
  price.map(p => p.cents * 2)
}

///|
/// What someone dances and buys.
priv struct Tally {
  mut dances : Halves
  mut cost : Halves
  mut purchases : Halves
}

///|
/// What a studio pays itself, or a formation costs.
priv struct Charge {
  mut count : Halves
  mut cost : Halves
}

///|
priv struct Invoice {
  ledger : Ledger
  studio : @rows.Studio
  audience : Audience
  rates : Rates
  professional : Rates
  tallies : Map[Int64, Tally]
  charges : Map[String, Charge]
  /// The entries by couple, the student first.
  couples : Array[(@rows.Person, @rows.Person, Array[Billed])]
}

///|
/// `Entry#invoice_studios`: who's billed for an entry.
fn Ledger::bills(self : Ledger, x : Billed, studio : Int64) -> Bool {
  let instructor = x.entry.instructor_id.bind(id => self.by_id.get(id))
  match invoice_studio(x.entry, x.lead, x.follow, instructor, self.event) {
    Some(id) => id == studio
    // Split
    None => [x.lead.studio_id, x.follow.studio_id].contains(Some(studio))
  }
}

///|
/// `generate_invoice`, for one studio.
fn Ledger::invoice(
  self : Ledger,
  studio : @rows.Studio,
  audience : Audience,
) -> Invoice raise {
  let event = self.event
  let here = Some(studio.id)
  let person = audience.person()
  let family = [studio.id, ..pairs(self.site.db, studio.id).map(p => p.id)]
  let within = (p : @rows.Person) => {
    p.studio_id is Some(id) && family.contains(id)
  }
  let theirs = person.map(person => {
    let ids = [person.id]
    for p in self.people {
      if p.invoice_to_id == Some(person.id) {
        ids.push(p.id)
      }
    }
    ids
  })
  let entries = self.entries.filter(x => {
    let professional = (p : @rows.Person) => {
      is_professional(p) && p.studio_id == here
    }
    let taught = professional(x.lead) || professional(x.follow)
    let billed = self.bills(x, studio.id)
    match theirs {
      Some(ids) =>
        (billed || taught) &&
        x.people().any(id => ids.contains(id)) &&
        // An instructor's own invoice leaves out what students pay for.
        !(audience is Instructor(_) && (is_student(x.lead) || is_student(x.follow)))
      None => {
        let together = within(x.lead) && within(x.follow)
        (billed && together) ||
        (taught && (x.professional() || !together))
      }
    }
  })
  let dancers : Map[Int64, @rows.Person] = Map([])
  for x in entries {
    dancers[x.lead.id] = x.lead
    dancers[x.follow.id] = x.follow
  }
  for p in self.people {
    let add = match theirs {
      Some(ids) => ids.contains(p.id)
      None => p.studio_id == here
    }
    if add {
      dancers[p.id] = p
    }
  }
  // Professionals who dance together are billed by whose studio they're from.
  let together = entries.filter(x => {
    x.professional() && [x.lead.studio_id, x.follow.studio_id].contains(here)
  })
  // Independent instructors get invoices of their own.
  let alone = (p : @rows.Person) => person is None && p.independent
  let entries = entries.filter(x => !alone(x.lead) && !alone(x.follow))
  let registration = if audience is Students {
    studio.student_registration_cost
  } else {
    None
  }
  let tallies : Map[Int64, Tally] = Map([])
  for id, p in dancers {
    let purchases = if p.studio_id == here {
      let package_ = match registration {
        Some(price) if is_student(p) => price.cents * 2
        _ => halves(self.package_of(p).bind(b => b.price))
      }
      let package_ = if self.paired.contains(id) {
        package_ / 2
      } else {
        package_
      }
      self.options(id).fold(init=package_, (sum, b) => sum + halves(b.price))
    } else {
      0L
    }
    tallies[id] = { dances: 0, cost: 0, purchases, }
  }
  let rates = self.rates(studio, by_student=audience.by_student())
  let professional = self.professional_rates()
  let charges : Map[String, Charge] = Map([])
  let charge = (name : String, count : Halves, cost : Halves) => {
    let to = charges.get_or_init(name, () => { count: 0, cost: 0, })
    to.count += count
    to.cost += cost
  }
  for x in entries {
    let split = if x.amateur() { 2L } else { 1 }
    for c in x.heats {
      let price = self.age_price(c).unwrap_or(rates.of(self.priced_as(c)))
      let category = self.category(c)
      if category is Some({ studio_cost_override: Some(cost), .. } as category) {
        // One that only the studio pays for, it pays for once.
        let only = category.cost_override == Some({ cents: 0, })
        let split = if only && x.lead.studio_id == x.follow.studio_id {
          1L
        } else {
          split
        }
        charge(category.name, 2 / split, cost.cents * 2 / split)
        if only {
          continue
        }
      }
      for p in [x.lead, x.follow] {
        if is_student(p) && tallies.get(p.id) is Some(tally) {
          tally.dances += 2 / split
          tally.cost += price / split
        }
      }
    }
  }
  for x in together {
    for c in x.heats {
      let name = match self.category(c) {
        Some(category) if category.cost_override is Some(_) => category.name
        _ => c.heat.category.unwrap_or("")
      }
      let price = professional.of(name)
      if price > 0 {
        for p in [x.lead, x.follow] {
          if tallies.get(p.id) is Some(tally) {
            tally.dances += 1
            tally.cost += price / 2
          }
        }
      }
    }
  }
  for id, p in dancers {
    guard tallies.get(id) is Some(tally) else { continue }
    if event.independent_instructors &&
      person is None &&
      (!is_professional(p) || p.independent) &&
      tally.dances == 0 {
      tally.purchases = 0
    }
    if is_professional(p) && p.studio_id != here {
      tallies.remove(id)
    }
  }
  if audience is WholeStudio {
    // Only those that a studio's instructor leads: nobody else is billed for them.
    for x in self.entries {
      guard x.lead.id == 0 &&
        x.follow.id == 0 &&
        x.entry.instructor_id.bind(id => self.by_id.get(id)) is Some(teacher) &&
        teacher.studio_id == here else {
        continue
      }
      for c in x.heats {
        if !c.is_solo() {
          continue
        }
        let name = "\{self.dance_name(c)} Formation"
        if !charges.contains(name) {
          let cost = if c.formation.all(f => is_professional(f.1)) {
            event.pro_solo_cost
          } else {
            event.studio_formation_cost
          }
          charge(name, 2, halves(cost))
        }
      }
    }
  }
  {
    ledger: self,
    studio,
    audience,
    rates,
    professional,
    tallies,
    charges,
    couples: by_couple(entries),
  }
}

///|
fn Ledger::dance_name(self : Ledger, c : Couple) -> String {
  self.agenda.dances.get(c.heat.dance_id).map(d => d.name).unwrap_or("")
}

///|
fn by_couple(
  entries : Array[Billed],
) -> Array[(@rows.Person, @rows.Person, Array[Billed])] {
  let entries = entries.copy()
  let level = (x : Billed) => (x.entry.level_id, x.entry.age_id)
  entries.stable_sort_by((a, b) => level(a).compare(level(b)))
  let groups : Map[
    (Int64, Int64),
    (@rows.Person, @rows.Person, Array[Billed]),
  ] = Map([])
  for x in entries {
    let (one, two) = if is_student(x.follow) {
      (x.follow, x.lead)
    } else {
      (x.lead, x.follow)
    }
    groups.get_or_init((one.id, two.id), () => (one, two, [])).2.push(x)
  }
  let list = groups.values().to_array()
  list.sort_by((a, b) => (a.0.id, a.1.id).compare((b.0.id, b.1.id)))
  list
}

///|
/// Whether someone is on this invoice.
fn Invoice::has(self : Invoice, p : @rows.Person) -> Bool {
  if self.audience.by_student() &&
    !(p.type_
    is Some("Student" | "Guest" | "Franchisee" | "Studio Staff")) {
    return false
  }
  match self.audience.person() {
    Some(person) => p.id == person.id || p.invoice_to_id == Some(person.id)
    None => true
  }
}

///|
/// Those on it, by name.
fn Invoice::people(
  self : Invoice,
  name : (String) -> String,
) -> Array[(@rows.Person, Tally)] {
  let list = []
  for id, tally in self.tallies {
    if self.ledger.by_id.get(id) is Some(p) && self.has(p) {
      list.push((p, tally))
    }
  }
  list.stable_sort_by((a, b) => name(a.0.name).lexical_compare(name(b.0.name)))
  list
}

///|
/// Amounts and counts as text.
fn Site::sums(
  self : Site,
  entries~ : Halves,
  dances~ : Halves,
  purchases~ : Halves,
) -> Map[String, Json] {
  let text = (amount : Halves) => Json::string(self.amount(cents(amount)))
  {
    "entries": Json::string(count_text(entries)),
    "dances": text(dances),
    "purchases": text(purchases),
    "total": text(dances + purchases),
  }
}

///|
/// What someone has bought from this studio, with their package last, and what it costs.
fn Invoice::bought(self : Invoice, p : @rows.Person) -> (String, Halves) {
  if p.studio_id != Some(self.studio.id) {
    return ("", 0)
  }
  let list : Map[String, Array[@rows.Billable]] = Map([])
  for b in self.ledger.options(p.id) {
    list.get_or_init(b.name, () => []).push(b)
  }
  if self.ledger.package_of(p) is Some(b) {
    list["\{p.type_.unwrap_or("")} \{b.name}"] = [b]
  }
  let names = []
  let mut price = 0L
  for name, items in list {
    names.push(
      if items.length() == 1 {
        name
      } else {
        "\{items.length()} × \{name}"
      },
    )
    for b in items {
      price += halves(b.price)
    }
  }
  (names.join(" + "), price)
}

///|
/// Everybody with something to pay for or something bought, with the totals.
fn Invoice::everybody(self : Invoice) -> Json {
  let site = self.ledger.site
  let all = { dances: 0, cost: 0, purchases: 0, }
  let rows : Array[Json] = []
  let row = (
    name : String,
    bought : String,
    price : Halves,
    dances : Halves,
    cost : Halves,
    purchases : Halves,
  ) => {
    all.dances += dances
    all.cost += cost
    all.purchases += purchases
    let shown = site.sums(entries=dances, dances=cost, purchases~)
    shown["name"] = Json::string(name)
    shown["bought"] = Json::string(bought)
    shown["price"] = Json::string(site.amount(cents(price)))
    rows.push(Json::object(shown))
  }
  for x in self.people(downcase) {
    let (p, tally) = x
    let (bought, price) = self.bought(p)
    if tally.purchases != 0 || tally.dances != 0 || bought != "" {
      row(p.name, bought, price, tally.dances, tally.cost, tally.purchases)
    }
  }
  let names = self.charges.keys().to_array()
  names.sort_by((a, b) => a.lexical_compare(b))
  for name in names {
    if self.charges.get(name) is Some(charge) {
      row(name, "", 0, charge.count, charge.cost, 0)
    }
  }
  {
    "rows": Json::array(rows),
    "total": Json::object(
      site.sums(
        entries=all.dances,
        dances=all.cost,
        purchases=all.purchases,
      ),
    ),
  }
}

///|
/// The same dances at one price: how many, and what they come to.
priv struct Priced {
  name : String
  each : Halves
  count : Halves
  amount : Halves
}

///|
/// How many share what an entry costs. `partner`: the other of a couple who get one invoice.
fn Invoice::share(self : Invoice, x : Couple, partner : Int64?) -> Int64 {
  let split = x.lead.studio_id != x.follow.studio_id
  if is_student(x.lead) && is_student(x.follow) {
    let both = partner is Some(id) && [x.lead.id, x.follow.id].contains(id)
    // A studio's invoice lists the entry once, for both of them.
    if both || (!self.audience.by_student() && !split) {
      1
    } else {
      2
    }
  } else if x.is_solo() && is_professional(x.lead) && is_professional(x.follow) {
    if split ||
      (self.audience.person() is Some(_) && !self.audience.by_student()) {
      2
    } else {
      1
    }
  } else {
    1
  }
}

///|
/// A couple's entries, by dance, and what they come to by what sets their price.
fn Invoice::entries(
  self : Invoice,
  couple : (@rows.Person, @rows.Person, Array[Billed]),
  partner : Int64?,
) -> (Json, Array[Priced]) {
  let ledger = self.ledger
  let site = ledger.site
  let (one, two, entries) = couple
  let heats = entries.iter().flat_map(x => x.heats.iter()).to_array()
  heats.stable_sort_by((a, b) => {
    let level = (c : Couple) => (c.entry.level_id, c.entry.age_id)
    match level(a).compare(level(b)) {
      0 =>
        match
          a.heat.category
          .unwrap_or("")
          .lexical_compare(b.heat.category.unwrap_or("")) {
          0 => ledger.dance_name(a).lexical_compare(ledger.dance_name(b))
          n => n
        }
      n => n
    }
  })
  let groups : Map[(String, String, String, String), Array[Couple]] = Map([])
  for c in heats {
    let dance = match c.solo.bind(s => s.combo_dance_id) {
      Some(id) if c.is_solo() => {
        let other = ledger.agenda.dances
          .get(id)
          .map(d => d.name)
          .unwrap_or("")
        "\{ledger.dance_name(c)} / \{other}"
      }
      _ => ledger.dance_name(c)
    }
    groups
    .get_or_init(
      (
        c.heat.category.unwrap_or(""),
        dance,
        c.level.map(l => l.name).unwrap_or(""),
        c.category(ledger.event),
      ),
      () => [],
    )
    .push(c)
  }
  let lines = []
  let rows : Array[Json] = []
  let mut count = 0L
  let mut total = 0L
  let instructor = self.audience.person() is Some(_) &&
    !self.audience.by_student()
  for key, group in groups {
    let (category, dance, level, age) = key
    let first = group[0]
    let pros = is_professional(first.lead) && is_professional(first.follow)
    let share = self.share(first, partner)
    let rates = if pros || instructor { self.professional } else { self.rates }
    let price = ledger
      .age_price(first)
      .unwrap_or(rates.of(ledger.priced_as(first)))
    let n = group.length().to_int64()
    let line = {
      name: ledger.charge_name(first),
      each: price,
      count: n * 2 / share,
      amount: price * n / share,
    }
    count += line.count
    total += line.amount
    lines.push(line)
    rows.push({
      "category": category,
      "dance": dance,
      "level": if pros && category == "Solo" { "Pro Solo" } else { level },
      "age": age,
      "count": count_text(line.count),
      "amount": site.amount(cents(line.amount)),
    })
  }
  (
    {
      "names": "\{one.name} / \{two.name}",
      "rows": Json::array(rows),
      "count": count_text(count),
      "total": site.amount(cents(total)),
    },
    lines,
  )
}

///|
/// What a student's invoice calls what sets a heat's price.
fn Ledger::charge_name(self : Ledger, c : Couple) -> String {
  let kind = c.heat.category.unwrap_or("")
  match self.priced_as(c) {
    name if name != kind => name
    "Solo" => "Routines"
    "Multi" => "Multi-dance events"
    _ => "Freestyles"
  }
}

///|
/// What the total is made of, from what's been bought and from the entries that are listed.
fn Invoice::made_of(
  self : Invoice,
  couple : Array[@rows.Person],
  purchases : Halves,
  lines : Array[Priced],
  total : Halves,
) -> Json {
  let site = self.ledger.site
  let list : Array[Json] = []
  let mut sum = 0L
  let add = (name : String, count : String, each : Halves?, amount : Halves) => {
    sum += amount
    list.push({
      "name": name,
      "count": count,
      "each": each.map(e => site.amount(cents(e))).unwrap_or(""),
      "amount": site.amount(cents(amount)),
    })
  }
  if purchases != 0 {
    let options = couple
      .iter()
      .filter(p => p.studio_id == Some(self.studio.id))
      .flat_map(p => self.ledger.options(p.id).iter())
      .to_array()
    let registration = options.fold(init=purchases, (sum, b) => {
      sum - halves(b.price)
    })
    let package_ = self.ledger.package_of(couple[0])
    if package_ is Some(_) || registration != 0 {
      let name = package_.map(b => b.name).unwrap_or("Registration")
      add(name, "", None, registration)
    }
    let groups : Map[(String, Halves), Int64] = Map([])
    for b in options {
      let key = (b.name, halves(b.price))
      groups[key] = groups.get(key).unwrap_or(0) + 1
    }
    for key, n in groups {
      add(key.0, n.to_string(), Some(key.1), key.1 * n)
    }
  }
  let kinds : Map[String, Array[Priced]] = Map([])
  for line in lines {
    kinds.get_or_init(line.name, () => []).push(line)
  }
  for name, lines in kinds {
    let each = if lines.all(l => l.each == lines[0].each) {
      Some(lines[0].each)
    } else {
      None
    }
    add(
      name,
      count_text(lines.fold(init=0L, (n, l) => n + l.count)),
      each,
      lines.fold(init=0L, (n, l) => n + l.amount),
    )
  }
  if total != sum {
    add("Adjustment", "", None, total - sum)
  }
  Json::array(list)
}

///|
/// What entries cost, for a student to see.
fn Invoice::prices(self : Invoice, p : @rows.Person) -> Json {
  let site = self.ledger.site
  let usual = { ..self.rates, own: Map([]), }
  let own = p.age_id.bind(id => self.ledger.by_age.get(id))
  let price = (own : @db.Money??, usual) => {
    own.unwrap_or(None).map(m => m.cents * 2).unwrap_or(usual)
  }
  let list = [("Freestyles", price(own.map(x => x.heat_cost), usual.heat))]
  let solo = price(own.map(x => x.solo_cost), usual.solo)
  if solo > 0 {
    list.push(("Routines", solo))
  }
  for x in self.ledger.own_prices {
    if !(x.0 is ("Closed" | "Open" | "Solo" | "Multi")) {
      list.push(x)
    }
  }
  let multi = price(own.map(x => x.multi_cost), usual.multi)
  if multi > 0 {
    list.push(("Multi-dance events", multi))
  }
  Json::array(
    list.map(x => {
      let shown : Json = {
        "name": x.0,
        "cost": "\{site.currency(cents(x.1))} per entry",
      }
      shown
    }),
  )
}

///|
/// A page or more for each student, or for both of a couple.
fn Invoice::students(self : Invoice, payments : Array[@rows.Payment]) -> Json {
  let ledger = self.ledger
  let site = ledger.site
  let partners = ledger.couples.values().to_array()
  let billed = self
    .people(name => name)
    .filter(x => {
      let (p, tally) = x
      is_student(p) &&
      !partners.contains(p.id) &&
      (
        p.package_id is Some(_) ||
        !ledger.options(p.id).is_empty() ||
        tally.cost != 0 ||
        tally.purchases != 0 ||
        tally.dances != 0
      )
    })
  let mut owed = 0L
  let list : Array[Json] = []
  for i, x in billed {
    let (p, tally) = x
    let partner = ledger.couples.get(p.id).bind(id => ledger.by_id.get(id))
    let theirs = partner.bind(p => self.tallies.get(p.id))
    let cost = tally.cost + theirs.map(t => t.cost).unwrap_or(0)
    let purchases = tally.purchases + theirs.map(t => t.purchases).unwrap_or(0)
    let total = cost + purchases
    owed += total
    let couple = [p]
    if partner is Some(partner) {
      couple.push(partner)
    }
    let details = []
    let lines = []
    for x in self.couples {
      if couple.any(p => p.id == x.0.id || p.id == x.1.id) {
        let (shown, some) = self.entries(x, partner.map(p => p.id))
        details.push(shown)
        lines.append(some)
      }
    }
    let last = i == billed.length() - 1 && !payments.is_empty()
    list.push({
      "names": couple.map(p => display_name(p.name)),
      "rates": self.prices(p),
      "charges": self.made_of(couple, purchases, lines, total),
      "total": site.currency(cents(total)),
      "payments": if last {
        site.paid(payments, owed, several=billed.length() > 1)
      } else {
        Json::null()
      },
      "entries": Json::array(details),
    })
  }
  Json::array(list)
}

///|
/// What's been paid, and what's left. `several`: whether to say what they all come to.
fn Site::paid(
  self : Site,
  payments : Array[@rows.Payment],
  owed : Halves,
  several~ : Bool,
) -> Json {
  let paid = payments.fold(init=0L, (sum, p) => sum + halves(p.amount))
  {
    "everyone": json_text(
      if several {
        Some(self.currency(cents(owed)))
      } else {
        None
      },
    ),
    "paid": Json::array(
      payments.map(p => {
        let shown : Json = {
          "date": p.date.map(short_date).unwrap_or(""),
          "amount": "-\{self.currency(p.amount.unwrap_or({ cents: 0, }))}",
        }
        shown
      }),
    ),
    "due": self.currency(cents(owed - paid)),
  }
}

///|
/// One studio's, instructor's or student's invoice.
fn Invoice::shown(self : Invoice, payments : Array[@rows.Payment]) -> Json {
  let by_student = self.audience.by_student()
  {
    "title": match self.audience.person() {
      Some(person) => display_name(person.name)
      None => self.studio.name
    },
    "studio": self.studio.name,
    "people": self.everybody(),
    "students": if by_student {
      self.students(payments)
    } else {
      Json::array([])
    },
    "entries": Json::array(
      if by_student {
        []
      } else {
        self.couples.map(x => self.entries(x, None).0)
      },
    ),
  }
}

///|
fn Site::print_invoices(
  self : Site,
  papersize : String?,
  event : @rows.Event,
  invoices : Array[Json],
  summary? : Json,
) -> Answer raise {
  let said = (text : String?) => {
    json_text(text.filter(text => !@web.is_blank(text)))
  }
  let data : Map[String, Json] = {
    "invoices": Json::array(invoices),
    "description": said(event.student_package_description),
    "payment_due": said(event.payment_due),
  }
  if summary is Some(summary) {
    data["summary"] = summary
  }
  self.print("invoice", papersize, data)
}

///|
/// A studio's, or one for each of its students.
fn Site::studio_invoice(
  self : Site,
  papersize : String?,
  id : Int64,
  students~ : Bool,
) -> Answer raise {
  let ledger = self.ledger()
  let invoice = ledger.invoice(
    find(self.db, id),
    if students { Students } else { WholeStudio },
  )
  self.print_invoices(papersize, ledger.event, [invoice.shown([])])
}

///|
/// One person's. `dancing`: with what they and those they pay for dance, and not just what a
/// professional does with others.
fn Site::person_invoice(
  self : Site,
  papersize : String?,
  id : Int64,
  dancing~ : Bool,
) -> Answer raise {
  let person : @rows.Person = find(self.db, id)
  let ledger = self.ledger()
  let studio : @rows.Studio = find(self.db, person.studio_id.unwrap_or(-1))
  let payments = if dancing {
    @rows.select(
      self.db,
      "WHERE person_id = ? ORDER BY date DESC, id",
      [Integer(id)],
    )
  } else {
    []
  }
  let audience = if dancing { Dancer(person) } else { Instructor(person) }
  let invoice = ledger.invoice(studio, audience)
  self.print_invoices(papersize, ledger.event, [invoice.shown(payments)])
}

///|
/// Every studio's, after a list of what each owes. The event's own staff are last.
fn Site::all_invoices(self : Site, papersize : String?) -> Answer raise {
  let ledger = self.ledger()
  let studios = ledger.studios.values().to_array()
  studios.stable_sort_by((a, b) => (a.id == 0).compare(b.id == 0))
  let rows : Array[Json] = []
  let invoices = []
  let all = { dances: 0, cost: 0, purchases: 0, }
  let mut people = 0
  for studio in studios {
    let invoice = ledger.invoice(studio, WholeStudio)
    let sum = { dances: 0, cost: 0, purchases: 0, }
    for _, tally in invoice.tallies {
      sum.dances += tally.dances
      sum.cost += tally.cost
      sum.purchases += tally.purchases
    }
    for _, charge in invoice.charges {
      sum.dances += charge.count
      sum.cost += charge.cost
    }
    let members = ledger.people
      .iter()
      .filter(p => p.studio_id == Some(studio.id))
      .count()
    let shown = self.sums(
      entries=sum.dances,
      dances=sum.cost,
      purchases=sum.purchases,
    )
    shown["name"] = Json::string(studio.name)
    shown["people"] = Json::string(members.to_string())
    rows.push(Json::object(shown))
    invoices.push(invoice.shown([]))
    all.dances += sum.dances
    all.cost += sum.cost
    all.purchases += sum.purchases
    people += members
  }
  let total = self.sums(
    entries=all.dances,
    dances=all.cost,
    purchases=all.purchases,
  )
  total["people"] = Json::string(people.to_string())
  self.print_invoices(
    papersize,
    ledger.event,
    invoices,
    summary={ "rows": Json::array(rows), "total": Json::object(total) },
  )
}
