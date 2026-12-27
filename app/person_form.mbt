///|
/// What the form for a person shows.
priv struct PersonForm {
  id : Int64?
  person : @rows.Person
  form : @web.Form
  /// Their name and number as they were typed, if they weren't saved.
  name : String?
  back : String?
  event : @rows.Event
  /// Where they were sent from, to go back to: `settings`, or a page.
  source : String?
  return_to : String?
  types : Array[(String, String)]
  studios : Array[(String, String)]
  levels : Array[(String, String)]
  ages : Array[(String, String)]
  /// Those from the same studio, who might not be free at the same time.
  others : Array[(String, String)]
  /// Those from the same studio who could be sent their invoice, family first.
  payers : Array[(String, String)]
  /// The tables that aren't for an option. None: this event has none.
  tables : Array[(String, String)]?
  packages : Array[(String, String)]
  options : Array[OfferedOption]
  days : Array[String]
  available : (String?, String?, String)
  questions : Array[Asked]
  /// Where a professional of the same name is.
  namesake : String?
}

///|
/// An option, and what the person has of it.
priv struct OfferedOption {
  id : Int64
  name : String
  /// Their package includes it.
  included : Bool
  count : Int64
  tables : Array[(String, String)]
  table : Int64?
}

///|
/// A question that comes with a package or an option, and their answer.
priv struct Asked {
  question : @rows.Question
  choices : Array[String]
  answer : @rows.Answer?
}

///|
/// The types of people in a studio, and on the event's staff.
let studio_types : Array[String] = [
  "Student", "Professional", "Guest", "Franchisee", "Studio Staff",
]

///|
let staff_types : Array[String] = [
  "Judge", "DJ", "Emcee", "Official", "Organizer", "Guest",
]

///|
fn same(names : Array[String]) -> Array[(String, String)] {
  names.map(n => (n, n))
}

///|
/// Rows of an id and a name, as a menu's choices.
fn Site::menu(
  self : Site,
  sql : String,
  args : Array[@db.Value],
) -> Array[(String, String)] raise {
  self.db
  .query(sql, args)
  .map(r => (r[0].int().unwrap_or(0).to_string(), r[1].text().unwrap_or("")))
}

///|
/// `Person#default_package`: the package they have, if it's for their type, or else their studio's
/// usual one, or else the first.
fn Site::with_package(self : Site, person : @rows.Person) -> @rows.Person raise {
  let kind = @db.opt_text(person.type_)
  let package_id = match person.package_id {
    Some(id) =>
      self.db
      .value("SELECT id FROM billables WHERE id = ? AND type IS ?", [
        Integer(id),
        kind,
      ])
      .int()
    None => None
  }
  let package_id = match (package_id, person.type_, person.studio_id) {
    (None, Some("Student" | "Professional" | "Guest" as kind), Some(studio)) =>
      self.db
      .value(
        "SELECT default_\{kind.to_lower()}_package_id FROM studios WHERE id = ?",
        [Integer(studio)],
      )
      .int()
    (id, _, _) => id
  }
  let package_id = match package_id {
    None =>
      self.db
      .value(
        "SELECT id FROM billables WHERE type IS ? ORDER BY \"order\" LIMIT 1",
        [kind],
      )
      .int()
    id => id
  }
  { ..person, package_id, }
}

///|
/// The packages for their type, with none first unless they have to have one. Someone new has no entries;
/// their id, 0, is also Nobody's, who has.
fn Site::packages_for(
  self : Site,
  person : @rows.Person,
  event : @rows.Event,
) -> Array[(String, String)] raise {
  let list = self.menu(
    "SELECT id, name FROM billables WHERE type IS ? ORDER BY \"order\"",
    [@db.opt_text(person.type_)],
  )
  let needed = event.package_required &&
    (
      !(is_student(person) || is_professional(person)) ||
      (person.id != 0 && directory(self.db).active(person))
    )
  if !list.is_empty() && !needed {
    list.insert(0, ("", ""))
  }
  list
}

///|
/// "🟢 Table 3 - Boston (4/10)": green while there's room, yellow when full, red when over.
fn table_text(
  number : Int64,
  name : String,
  seated : Int64,
  size : Int64,
) -> String {
  let light = if seated < size {
    "🟢"
  } else if seated == size {
    "🟡"
  } else {
    "🔴"
  }
  let name = if seated == 0 { "Empty" } else { name }
  "\{light} Table \{number} - \{name} (\{seated}/\{size})"
}

///|
/// The names of the studios at a table: rows of a table's id and a studio's name.
fn studios_at(db : @db.Db, sql : String) -> Map[Int64, Array[String]] raise {
  let at : Map[Int64, Array[String]] = Map([])
  for r in db.query(sql, []) {
    if r is [Integer(table), Text(name)] {
      at.get_or_init(table, () => []).push(name)
    }
  }
  for list in at.values() {
    list.sort_by((a, b) => a.lexical_compare(b))
  }
  at
}

///|
/// The tables that aren't for an option, by number.
fn Site::tables_menu(
  self : Site,
  event : @rows.Event,
) -> Array[(String, String)]? raise {
  if self.db.count("SELECT count(*) FROM tables", []) == 0 {
    return None
  }
  let studios = studios_at(
    self.db,
    "SELECT DISTINCT p.table_id, s.name FROM people p JOIN studios s ON s.id = p.studio_id WHERE p.table_id IS NOT NULL",
  )
  Some(
    self.db
    .query(
      "SELECT t.id, t.number, t.size, (SELECT count(*) FROM people WHERE table_id = t.id) FROM tables t WHERE t.option_id IS NULL ORDER BY t.number",
      [],
    )
    .map(r => {
      let id = r[0].int().unwrap_or(0)
      let size = match r[2].int() {
        None | Some(0) => event.table_size.unwrap_or(10)
        Some(n) => n
      }
      (
        id.to_string(),
        table_text(
          r[1].int().unwrap_or(0),
          studios.get(id).unwrap_or([]).join(", "),
          r[3].int().unwrap_or(0),
          size,
        ),
      )
    }),
  )
}

///|
/// The options, and which of them the person has. Tables with someone from their studio come first,
/// then those with room.
fn Site::offered_options(
  self : Site,
  person : @rows.Person,
  event : @rows.Event,
) -> Array[OfferedOption] raise {
  let options : Array[@rows.Billable] = @rows.select(
    self.db,
    "WHERE type = 'Option' ORDER BY \"order\"",
    [],
  )
  let included = names_by_id(
    self.db,
    "SELECT option_id, '' FROM package_includes WHERE package_id IS ?",
    [@db.opt_int(person.package_id)],
  )
  let theirs : Array[@rows.PersonOption] = if person.id == 0 {
    []
  } else {
    @rows.select(self.db, "WHERE person_id = ? ORDER BY id", [
      Integer(person.id),
    ])
  }
  let studios = studios_at(
    self.db,
    "SELECT DISTINCT o.table_id, s.name FROM person_options o JOIN people p ON p.id = o.person_id JOIN studios s ON s.id = p.studio_id WHERE o.table_id IS NOT NULL",
  )
  let tables = self.db.query(
    "SELECT t.option_id, t.id, t.number, t.size, (SELECT count(*) FROM person_options WHERE table_id = t.id), EXISTS (SELECT 1 FROM person_options o JOIN people p ON p.id = o.person_id WHERE o.table_id = t.id AND p.studio_id IS ?) FROM tables t WHERE t.option_id IS NOT NULL ORDER BY t.id",
    [@db.opt_int(person.studio_id)],
  )
  options.map(option => {
    let usual = [option.table_size, event.table_size]
      .iter()
      .filter_map(n => n)
      .find_first(n => n > 0)
      .unwrap_or(10L)
    let menu = tables
      .filter(r => r[0].int() == Some(option.id))
      .map(r => {
        let size = match r[3].int() {
          Some(n) if n > 0 => n
          _ => usual
        }
        let id = r[1].int().unwrap_or(0)
        let number = r[2].int().unwrap_or(0)
        let seated = r[4].int().unwrap_or(0)
        let text = table_text(
          number,
          studios.get(id).unwrap_or([]).join(", "),
          seated,
          size,
        )
        let near = if r[5].bool() { 0 } else { 1 }
        ((near, seated.compare(size), number), (id.to_string(), text))
      })
    menu.stable_sort_by((a, b) => a.0.compare(b.0))
    let has = theirs.filter(o => o.option_id == option.id)
    {
      id: option.id,
      name: option.name,
      included: included.contains(option.id),
      count: has.length().to_int64(),
      tables: menu.map(t => t.1),
      table: has.last().bind(o => o.table_id),
    }
  })
}

///|
/// The questions that come with a package and options, in order, with a person's answers.
fn Site::questions(
  self : Site,
  person : Int64,
  package_ : Int64?,
  options : Array[Int64],
) -> Array[Asked] raise {
  let questions : Array[@rows.Question] = @rows.select(
    self.db,
    "WHERE billable_id IN (SELECT option_id FROM package_includes WHERE package_id IS ?) OR billable_id IN (SELECT value FROM json_each(?)) ORDER BY \"order\"",
    [
      @db.opt_int(package_),
      Text("[\{options.map(i => i.to_string()).join(",")}]"),
    ],
  )
  if questions.is_empty() {
    return []
  }
  let answers : Array[@rows.Answer] = @rows.select(
    self.db,
    "WHERE person_id = ?",
    [Integer(person)],
  )
  let answers = by(answers, a => a.question_id)
  questions.map(question => {
    let choices = match
      (@json.parse(question.choices.unwrap_or("[]")) catch {
        _ => Json::null()
      }) {
      Array(list) =>
        list.filter_map(c => {
          match c {
            String(text) => Some(text)
            _ => None
          }
        })
      _ => []
    }
    { question, choices, answer: answers.get(question.id), }
  })
}

///|
/// The options they've chosen themselves, or have a table for.
fn Site::options_of(self : Site, person : Int64) -> Array[Int64] raise {
  self.db
  .query("SELECT DISTINCT option_id FROM person_options WHERE person_id = ?", [
    Integer(person),
  ])
  .filter_map(r => r[0].int())
}

///|
/// The form, with `person` as it's to be shown: from the database, or as it was sent.
fn Site::person_form(
  self : Site,
  id : Int64?,
  person : @rows.Person,
  errors : Array[@web.FieldError],
  types~ : Array[String],
  typed? : @web.Fields,
  source? : String,
  return_to? : String,
) -> PersonForm raise {
  let event = self.event()
  let person = self.with_package(person)
  let studio = @db.opt_int(person.studio_id)
  let me = @db.opt_int(id)
  let last = last_name(person.name)
  let payers = self.menu(
    "SELECT id, name FROM people WHERE studio_id IS ? AND type = 'Student' AND invoice_to_id IS NULL AND id IS NOT ? ORDER BY name",
    [studio, me],
  )
  let family = (p : (String, String)) => last_name(p.1) == last
  let available = person.available.unwrap_or("")
  let days = days_of(event.date.unwrap_or(""))
  {
    id,
    person,
    form: { model: "person", errors, },
    name: match typed {
      Some(form) => form.text("name")
      None => if id is None { None } else { Some(person.name) }
    },
    back: match typed {
      Some(form) if person.type_ is Some("Student" | "Professional") =>
        form.text("back")
      _ => number_text_of(person.back)
    },
    event,
    source,
    return_to,
    types: same(types),
    studios: self.menu("SELECT id, name FROM studios ORDER BY id", []),
    levels: self
    .menu("SELECT id, name FROM levels ORDER BY id", [])
    .filter(l => {
      event.solo_level_id is None ||
      @web.cast_int(l.0).unwrap_or(0) < event.solo_level_id.unwrap_or(0)
    }),
    ages: self.menu("SELECT id, description FROM ages ORDER BY id", []),
    others: self.menu(
      "SELECT id, name FROM people WHERE studio_id IS ? AND id IS NOT ? ORDER BY name",
      [studio, me],
    ),
    payers: [..payers.filter(family), ..payers.filter(p => !family(p))],
    tables: self.tables_menu(event),
    packages: self.packages_for(person, event),
    options: self.offered_options(person, event),
    days,
    available: if available is ['<' | '>' as when, .. rest] &&
      @web.cut(rest.to_owned(), "T") is (day, Some(time)) {
      (Some(when.to_string()), Some(day), time)
    } else {
      (None, days.get(0), "12:00")
    },
    questions: self.questions(
      person.id,
      person.package_id,
      self.options_of(person.id),
    ),
    namesake: self.db
    .value(
      "SELECT s.name FROM studios s JOIN people p ON p.studio_id = s.id WHERE p.name = ? ORDER BY p.id LIMIT 1",
      [Text(person.name)],
    )
    .text(),
  }
}

///|
fn last_name(name : String) -> String {
  names_of(name).get(0).unwrap_or("")
}

///|
fn number_text_of(n : Int64?) -> String? {
  n.map(n => n.to_string())
}

///|
/// Whether to say how to share an instructor between studios: someone tried to add them twice.
fn PersonForm::twice(self : PersonForm) -> Bool {
  is_professional(self.person) &&
  self.form.errors
  .iter()
  .any(e => e.field == "name" && e.message == "has already been taken")
}

///|
/// Whether there's anything to be billed for that someone else could pay.
fn PersonForm::billed(self : PersonForm) -> Bool {
  self.person.type_ is Some("Student" | "Guest" | "Franchisee" | "Studio Staff") &&
  !(self.packages.is_empty() && self.options.is_empty())
}

///|
/// Whether heats are put in an order that can allow for when someone can come.
fn PersonForm::timed(self : PersonForm) -> Bool {
  self.event.heat_order is ("R" | "A")
}

///|
/// A new person: in a studio, or on the event's staff.
fn Site::person_new(
  self : Site,
  page : Page,
  studio : String?,
  source : String?,
) -> Page raise {
  let person : @rows.Person = @rows.Row::blank()
  let studio = if studio == Some("0") {
    None
  } else {
    studio.map(s => @web.cast_int(s).unwrap_or(0))
  }
  let (person, types) = match studio {
    Some(id) => {
      let _ : @rows.Studio = find(self.db, id)
      ({ ..person, studio_id: Some(id), type_: Some("Student"), }, studio_types)
    }
    None => (person, staff_types)
  }
  page.showing(
    person_new(self, self.person_form(None, person, [], types~, source?)),
  )
}

///|
/// The types a person could be changed to.
fn types_for(person : @rows.Person) -> Array[String] {
  if person.studio_id == Some(0) {
    staff_types
  } else {
    studio_types
  }
}

///|
/// What removing someone does: takes them out, or once the event is locked, scratches their heats
/// or puts them back.
priv enum Removal {
  Remove(can~ : Bool)
  Scratch
  Restore
}

///|
fn Site::removal(self : Site, event : @rows.Event, id : Int64) -> Removal raise {
  if !event.locked {
    return Remove(can=true)
  }
  let heats = self.heats_of(id)
  if heats.iter().any(h => h.number.unwrap_or(0) < 0) {
    Restore
  } else if heats.iter().any(h => h.number.unwrap_or(0) > 0) {
    Scratch
  } else {
    Remove(can=false)
  }
}

///|
fn Site::person_edit(
  self : Site,
  page : Page,
  id : Int64,
  return_to : String?,
) -> Page raise {
  self.person_edit_page(page, id, find(self.db, id), [], return_to)
}

///|
fn Site::person_edit_page(
  self : Site,
  page : Page,
  id : Int64,
  person : @rows.Person,
  errors : Array[@web.FieldError],
  return_to : String?,
  typed? : @web.Fields,
) -> Page raise {
  let form = self.person_form(
    Some(id),
    person,
    errors,
    types=types_for(person),
    typed?,
    return_to?=return_to.bind(own_page),
  )
  page.showing(person_edit(self, id, form, self.removal(form.event, id)))
}

///|
/// A page to go back to, if it's one of this site's.
fn own_page(path : String) -> String? {
  if path is ['/', .. rest] && !(rest is ['/' | '\\', ..]) {
    Some(path)
  } else {
    None
  }
}

///|
/// The parts of the form that depend on someone's type or package, as the page's script asks for
/// them when one is chosen.
fn Site::person_parts(
  self : Site,
  params : @web.Params,
  type_only~ : Bool,
) -> Answer raise {
  let number = name => params.get(name).bind(@web.cast_int)
  let person : @rows.Person = match params.get("id") {
    Some(id) => find(self.db, @web.cast_int(id).unwrap_or(0))
    None =>
      {
        ..@rows.Row::blank(),
        studio_id: if type_only {
          number("studio_id")
        } else {
          None
        },
      }
  }
  let person = { ..person, type_: params.get("type"), }
  let person = if type_only {
    person
  } else {
    { ..person, package_id: number("package_id"), }
  }
  let person = self.with_package(person)
  let event = self.event()
  let options : Broadcast = {
    stream: "",
    action: "replace",
    target: "options-select",
    content: person_options(self.offered_options(person, event)),
  }
  if !type_only {
    return { response: options.response(), broadcasts: [], }
  }
  let packages : Broadcast = {
    stream: "",
    action: "replace",
    target: "package-select",
    content: person_package(self, self.packages_for(person, event), person),
  }
  let both = packages.response()
  { response: { ..both, body: both.body + options.markup(), }, broadcasts: [], }
}

///|
/// The questions for a package and options that have been chosen but not saved.
fn Site::person_questions(self : Site, params : @web.Params) -> Answer raise {
  let number = name => params.get(name).bind(@web.cast_int)
  let person = number("person_id").unwrap_or(0)
  if person != 0 {
    let _ : @rows.Person = find(self.db, person)
  }
  let list = self.questions(
    person,
    number("package_id"),
    params.all("option_ids").filter_map(@web.cast_int),
  )
  {
    response: @web.Response::html(
      person_asked({ model: "person", errors: [], }, list),
    ),
    broadcasts: [],
  }
}

///|
fn PersonForm::studio_name(self : PersonForm) -> String {
  let id = number_text_of(self.person.studio_id).unwrap_or("")
  self.studios.iter().find_first(s => s.0 == id).map(s => s.1).unwrap_or("")
}
