///|
/// Whom packages can be for, in the order they're listed.
let package_types : Array[String] = [
  "Student", "Professional", "Guest", "Franchisee", "Studio Staff", "Judge", "DJ",
  "Emcee", "Official", "Organizer",
]

///|
fn is_option(billable : @rows.Billable) -> Bool {
  billable.type_ == Some("Option")
}

///|
fn Site::billables(self : Site, type_ : String) -> Array[@rows.Billable] raise {
  @rows.select(self.db, "WHERE type = ? ORDER BY \"order\"", [Text(type_)])
}

///|
/// What's charged for: packages by type, options, the event's own prices, and discounts by age.
priv struct Prices {
  packages : Array[(String, Array[@rows.Billable])]
  options : Array[@rows.Billable]
  event : @rows.Event
  form : @web.Form
  discounts : Array[@rows.AgeCost]
  /// Every age, by its short name.
  ages : Array[(String, String)]
}

///|
/// Whether another age can have a discount.
fn Prices::more_ages(self : Prices) -> Bool {
  self.ages.any(a => !self.discounts.any(d => d.age_id.to_string() == a.0))
}

///|
fn Site::prices(self : Site) -> Prices raise {
  let packages = []
  for type_ in package_types {
    let list = self.billables(type_)
    if !list.is_empty() {
      packages.push((type_, list))
    }
  }
  {
    packages,
    options: self.billables("Option"),
    event: self.event(),
    form: { model: "event", errors: [], },
    discounts: @rows.select(self.db, "ORDER BY age_id", []),
    ages: self.menu("SELECT id, category FROM ages ORDER BY id", []),
  }
}

///|
/// How tall the description's box is: its lines and one more, or two.
fn lines_and_one(text : String?) -> Int32 {
  if blank(text) {
    return 2
  }
  let text = text.unwrap_or("")
  let breaks = text.iter().filter(c => c == '\n').count()
  (breaks + (if text.has_suffix("\n") { 1 } else { 2 })).to_int()
}

///|
/// `/billables`, which only the page of answers links to: the prices without the discounts.
fn Site::billables_index(self : Site, page : Page) -> Page raise {
  page.showing(billables_index(self, page, self.prices()))
}

///|
/// The settings' tab with prices, where everything here comes back to.
fn Site::prices_page(self : Site, page : Page) -> Page raise {
  {
    ..page.showing(prices_page(self, page, self.prices())),
    above: Some(settings_tabs("Prices")),
    main: "container mx-auto mt-10 px-5 flex",
  }
}

///|
/// The event as the form on that tab has it.
fn change_prices(was : @rows.Event, form : @web.Fields) -> @rows.Event {
  let money = (field, was : @db.Money?) => {
    match form.text(field) {
      Some(typed) => @db.cast_money(typed)
      None => was
    }
  }
  let text = (field, was : String?) => {
    match form.text(field) {
      Some(typed) => Some(typed)
      None => was
    }
  }
  {
    ..was,
    package_required: match form.text("package_required") {
      Some(checked) => checked == "1"
      None => was.package_required
    },
    student_package_description: text(
      "student_package_description",
      was.student_package_description,
    ),
    payment_due: text("payment_due", was.payment_due),
    proam_studio_invoice: form
    .text("proam_studio_invoice")
    .unwrap_or(was.proam_studio_invoice),
    heat_cost: money("heat_cost", was.heat_cost),
    solo_cost: money("solo_cost", was.solo_cost),
    multi_cost: money("multi_cost", was.multi_cost),
    pro_heat_cost: money("pro_heat_cost", was.pro_heat_cost),
    pro_solo_cost: money("pro_solo_cost", was.pro_solo_cost),
    pro_multi_cost: money("pro_multi_cost", was.pro_multi_cost),
    studio_formation_cost: money(
      "studio_formation_cost",
      was.studio_formation_cost,
    ),
    // Saving any of the settings puts these right.
    dance_limit: if was.dance_limit == Some(0) {
      None
    } else {
      was.dance_limit
    },
    closed_scoring: if was.include_closed && !was.include_open {
      "="
    } else {
      was.closed_scoring
    },
  }
}

///|
/// Saves the event's prices. The other settings are still showcase's.
fn Site::save_prices(self : Site, form : @web.Fields) -> Answer raise {
  let ours = [
    "package_required", "student_package_description", "payment_due", "proam_studio_invoice",
    "heat_cost", "solo_cost", "multi_cost", "pro_heat_cost", "pro_solo_cost", "pro_multi_cost",
    "studio_formation_cost",
  ]
  guard form.text("heat_cost") is Some(_) &&
    form.keys().iter().all(k => ours.contains(k)) else {
    raise NotFound
  }
  let was = self.event()
  ignore(@rows.update(self.db, was, change_prices(was, form)))
  self.redirect(self.prices_path(), notice="Event was successfully updated.")
}

///|
/// A question in an option's form. `at`: what the form calls it.
priv struct QuestionForm {
  form : @web.Form
  question : @rows.Question
  choices : Array[String]
}

///|
/// The form of a package or an option.
priv struct BillableForm {
  id : Int64?
  form : @web.Form
  billable : @rows.Billable
  /// The options a package may include, or the packages an option may be in, and whether it is.
  includes : Array[(@rows.Billable, Bool)]
  questions : Array[QuestionForm]
}

///|
fn BillableForm::option(self : BillableForm) -> Bool {
  is_option(self.billable)
}

///|
fn BillableForm::kind(self : BillableForm) -> String {
  if self.option() {
    "option"
  } else {
    "package"
  }
}

///|
/// The name of the boxes for what it includes, or is included by.
fn boxes(billable : @rows.Billable) -> String {
  if is_option(billable) {
    "packages"
  } else {
    "options"
  }
}

///|
/// What it includes, or is included by, now.
fn Site::included(self : Site, billable : @rows.Billable) -> Array[Int64] raise {
  let sql = if is_option(billable) {
    "SELECT package_id FROM package_includes WHERE option_id = ?"
  } else {
    "SELECT option_id FROM package_includes WHERE package_id = ?"
  }
  self.db.query(sql, [Integer(billable.id)]).filter_map(r => r[0].int())
}

///|
/// What it could include, or be included by. Only those who dance or watch have packages with options
/// in an option's form.
fn Site::includable(
  self : Site,
  billable : @rows.Billable,
) -> Array[@rows.Billable] raise {
  if is_option(billable) {
    [
      ..self.billables("Student"),
      ..self.billables("Guest"),
      ..self.billables("Professional"),
    ]
  } else {
    self.billables("Option")
  }
}

///|
fn choices_of(question : @rows.Question) -> Array[String] {
  match
    (@json.parse(question.choices.unwrap_or("[]")) catch { _ => Json::null() }) {
    Array(list) =>
      list.filter_map(c => {
        match c {
          String(text) => Some(text)
          _ => None
        }
      })
    _ => []
  }
}

///|
/// Choices as Rails keeps them. None at all is no list.
fn choices_text(choices : Array[String]) -> String? {
  if choices.is_empty() {
    return None
  }
  Some(
    Json::array(choices.map(c => Json::string(c)))
    .stringify()
    .replace_all(old="&", new="\\u0026")
    .replace_all(old="<", new="\\u003c")
    .replace_all(old=">", new="\\u003e"),
  )
}

///|
/// `typed`: what was sent, when it's shown again because it couldn't be saved.
fn Site::billable_form(
  self : Site,
  billable : @rows.Billable,
  errors~ : Array[@web.FieldError] = [],
  typed? : @web.Fields,
  asked? : Array[AskedNow],
) -> BillableForm raise {
  let had = self.included(billable)
  let boxes = typed.map(form => form.under(boxes(billable)))
  let included = (id : Int64) => {
    match boxes {
      Some(boxes) if !boxes.keys().is_empty() =>
        boxes.text(id.to_string()) == Some("1")
      _ => had.contains(id)
    }
  }
  let asked = match asked {
    Some(asked) => asked
    None => if is_option(billable) { self.asked_of(billable.id) } else { [] }
  }
  {
    id: if billable.id == 0 {
      None
    } else {
      Some(billable.id)
    },
    form: { model: "billable", errors, },
    billable,
    includes: self.includable(billable).map(b => (b, included(b.id))),
    questions: asked.mapi((i, a) => {
      form: { model: "billable[questions_attributes][\{i}]", errors: a.errors, },
      question: a.now,
      choices: choices_of(a.now),
    }),
  }
}

///|
/// The form for a new package, or for a new option unless it says package.
fn Site::billable_new(self : Site, page : Page, kind : String?) -> Page raise {
  let new : @rows.Billable = {
    ..@rows.Row::blank(),
    type_: Some(if kind == Some("package") { "Student" } else { "Option" }),
  }
  page.showing(billable_page(self, self.billable_form(new)))
}

///|
fn Site::billable_edit(self : Site, page : Page, id : Int64) -> Page raise {
  page.showing(billable_page(self, self.billable_form(find(self.db, id))))
}

///|
/// The package or option as the form has it.
fn change_billable(was : @rows.Billable, form : @web.Fields) -> @rows.Billable {
  {
    ..was,
    type_: match form.text("type") {
      Some(type_) => Some(type_)
      None => was.type_
    },
    name: form.text("name").map(@web.strip).unwrap_or(was.name),
    price: match form.text("price") {
      Some(typed) => @db.cast_money(typed)
      None => was.price
    },
    couples: match form.text("couples") {
      Some(checked) => checked == "1"
      None => was.couples
    },
    table_size: form.int("table_size").unwrap_or(was.table_size),
  }
}

///|
/// A question that's there, or a new one, and what the form does to it.
priv struct AskedNow {
  was : @rows.Question?
  now : @rows.Question
  gone : Bool
  errors : Array[@web.FieldError]
}

///|
fn Site::asked_of(self : Site, id : Int64) -> Array[AskedNow] raise {
  let questions : Array[@rows.Question] = @rows.select(
    self.db,
    "WHERE billable_id = ? ORDER BY id",
    [Integer(id)],
  )
  questions.map(q => { was: Some(q), now: q, gone: false, errors: [], })
}

///|
/// An option's questions as the form has them. One whose text was cleared stays as it is: there's a
/// button to remove it.
fn Site::asked_in(
  self : Site,
  id : Int64,
  form : @web.Fields,
) -> Array[AskedNow] raise {
  let list = self.asked_of(id)
  let form = form.under("questions_attributes")
  for key in form.keys() {
    let typed = form.under(key)
    let gone = typed.text("_destroy") is Some("1" | "true")
    let empty = blank(typed.text("question_text"))
    let at = match typed.text("id") {
      Some(text) if !@web.is_blank(text) =>
        match list.search_by(a => a.was.map(q => q.id) == @web.cast_int(text)) {
          Some(at) => Some(at)
          None => raise NotFound
        }
      _ => None
    }
    if (gone && at is None) || (empty && !gone) {
      continue
    }
    let was = at
      .map(at => list[at].now)
      .unwrap_or({ ..@rows.Row::blank(), billable_id: id, })
    if gone {
      list[at.unwrap()] = { ..list[at.unwrap()], gone: true, }
      continue
    }
    let now = {
      ..was,
      question_text: typed.text("question_text").unwrap_or(was.question_text),
      question_type: typed.text("question_type").unwrap_or(was.question_type),
      choices: match typed.text("choices") {
        Some(text) => {
          let choices = text
            .split("\n")
            .map(line => @web.strip(line.to_owned()))
            .filter(line => line != "")
            .to_array()
          // Kept as it was written if it says the same.
          if choices == choices_of(was) && !choices.is_empty() {
            was.choices
          } else {
            choices_text(choices)
          }
        }
        None => was.choices
      },
      order: typed.int("order").unwrap_or(was.order),
    }
    let changed = {
      was: at.bind(at => list[at].was),
      now,
      gone: false,
      errors: self.question_errors(at.map(_ => was), now),
    }
    match at {
      Some(at) => list[at] = changed
      None => list.push(changed)
    }
  }
  list
}

///|
fn Site::question_errors(
  self : Site,
  was : @rows.Question?,
  now : @rows.Question,
) -> Array[@web.FieldError] raise {
  // One that hasn't changed isn't looked at.
  if was == Some(now) {
    return []
  }
  let errors : Array[@web.FieldError] = []
  if !(now.question_type is ("radio" | "textarea")) {
    if @web.is_blank(now.question_type) {
      errors.push({ field: "question_type", message: "can't be blank", })
    }
    errors.push({
      field: "question_type",
      message: "is not included in the list",
    })
  }
  if now.question_type == "radio" && choices_of(now).is_empty() {
    errors.push({
      field: "choices",
      message: "must be present for radio questions",
    })
  }
  if was is Some(was) &&
    was.question_type != now.question_type &&
    self.db.count("SELECT count(*) FROM answers WHERE question_id = ?", [
      Integer(was.id),
    ]) >
    0 {
    errors.push({
      field: "question_type",
      message: "cannot be changed when answers exist",
    })
  }
  errors
}

///|
fn Site::billable_errors(
  self : Site,
  billable : @rows.Billable,
  asked : Array[AskedNow],
) -> Array[@web.FieldError] raise {
  let errors : Array[@web.FieldError] = []
  if @web.is_blank(billable.name) {
    errors.push({ field: "name", message: "can't be blank", })
  }
  if self.db.count(
      "SELECT count(*) FROM billables WHERE name = ? AND type IS ? AND id <> ?",
      [Text(billable.name), @db.opt_text(billable.type_), Integer(billable.id)],
    ) >
    0 {
    errors.push({ field: "name", message: "has already been taken", })
  }
  if billable.price is None {
    errors.push({ field: "price", message: "can't be blank", })
  }
  for a in asked {
    for e in a.errors {
      let error : @web.FieldError = {
        field: "questions \{e.field}",
        message: e.message,
      }
      if !errors.contains(error) {
        errors.push(error)
      }
    }
  }
  errors
}

///|
/// Saves an option's questions. Answers that are no longer a choice are forgotten, and with a question
/// go all of its answers.
fn Site::save_questions(
  self : Site,
  id : Int64,
  asked : Array[AskedNow],
) -> Unit raise {
  for a in asked {
    match a.was {
      None => ignore(@rows.insert(self.db, { ..a.now, billable_id: id, }))
      Some(was) if a.gone => ignore(destroy(self.db, "questions", [was.id]))
      Some(was) => {
        if a.now.question_type == "radio" && was.choices != a.now.choices {
          let left = choices_of(a.now)
          for choice in choices_of(was) {
            if !left.contains(choice) {
              self.db.exec(
                "UPDATE answers SET answer_value = NULL WHERE question_id = ? AND answer_value = ?",
                [Integer(was.id), Text(choice)],
              )
            }
          }
        }
        ignore(@rows.update(self.db, was, a.now))
      }
    }
  }
}

///|
/// Includes what was checked, and what wasn't no more. A form without the boxes, as the one for the
/// size of an option's tables is, leaves them as they are.
fn Site::save_includes(
  self : Site,
  billable : @rows.Billable,
  form : @web.Fields,
) -> Unit raise {
  let checked = form.under(boxes(billable))
  if checked.keys().is_empty() {
    return
  }
  let had = self.included(billable)
  let all : Array[@rows.Billable] = @rows.select(
    self.db,
    if is_option(billable) {
      "WHERE type IN ('Student', 'Guest', 'Professional') ORDER BY id"
    } else {
      "WHERE type = 'Option' ORDER BY id"
    },
    [],
  )
  for other in all {
    let (package_id, option_id) = if is_option(billable) {
      (other.id, billable.id)
    } else {
      (billable.id, other.id)
    }
    let wanted = checked
      .text(other.id.to_string())
      .bind(@web.cast_int)
      .unwrap_or(0) ==
      1
    if wanted && !had.contains(other.id) {
      let new : @rows.PackageInclude = {
        ..@rows.Row::blank(),
        package_id,
        option_id,
      }
      ignore(@rows.insert(self.db, new))
    } else if !wanted && had.contains(other.id) {
      self.db.exec(
        "DELETE FROM package_includes WHERE package_id = ? AND option_id = ?",
        [Integer(package_id), Integer(option_id)],
      )
    }
  }
}

///|
/// Saves a package or an option, new or not. `from`: the page that it was sent from.
fn Site::billable_save(
  self : Site,
  page : Page,
  was : @rows.Billable?,
  form : @web.Fields,
  from? : String,
) -> Answer raise {
  let billable = match was {
    Some(was) => change_billable(was, form)
    None => {
      let last = self.db.value("SELECT max(\"order\") FROM billables", []).int()
      {
        ..change_billable(@rows.Row::blank(), form),
        order: Some(last.unwrap_or(0) + 1),
      }
    }
  }
  let asked = self.asked_in(billable.id, form)
  let errors = self.billable_errors(billable, asked)
  if !errors.is_empty() {
    let form = self.billable_form(billable, errors~, typed=form, asked~)
    return page.showing(billable_page(self, form)).answer(self, status=422)
  }
  self.db.transaction(() => {
    let id = match was {
      Some(was) => {
        ignore(@rows.update(self.db, was, billable))
        was.id
      }
      None => @rows.insert(self.db, billable)
    }
    self.save_questions(id, asked)
    self.save_includes({ ..billable, id, }, form)
  })
  // The page of an option's tables has a form for their size.
  let back = match from {
    Some(from) if from.contains("/tables") => own_page(from)
    _ => None
  }
  self.redirect(
    back.unwrap_or(self.prices_path()),
    notice="\{billable.name} was successfully \{if was is None { "created" } else { "updated" }}.",
  )
}

///|
/// Moves a package or option to another's place among those of its type.
fn Site::billable_drop(self : Site, request : @web.Request) -> Answer raise {
  let id = name => request.params.get(name).bind(@web.cast_int).unwrap_or(-1)
  let source : @rows.Billable = find(self.db, id("source"))
  let target : @rows.Billable = find(self.db, id("target"))
  let (from, to) = (source.order.unwrap_or(0), target.order.unwrap_or(0))
  let (low, high) = if from > to { (to, from) } else { (from, to) }
  let type_ = source.type_.unwrap_or("")
  self.db.transaction(() => {
    let between : Array[@rows.Billable] = @rows.select(
      self.db,
      "WHERE type = ? AND \"order\" BETWEEN ? AND ? ORDER BY \"order\"",
      [Text(type_), Integer(low), Integer(high)],
    )
    let n = between.length()
    let places = between.map(b => b.order)
    for i, billable in between {
      let place = if from > to { (i + 1) % n } else { (i + n - 1) % n }
      ignore(
        @rows.update(self.db, billable, { ..billable, order: places[place], }),
      )
    }
  })
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return self.redirect(self.billables_path())
  }
  let target = request.params.get("id").unwrap_or("")
  let update = {
    stream: "",
    action: "replace",
    target,
    content: billables_group(self, self.billables(type_), target),
  }
  { response: update.response(), broadcasts: [], }
}

///|
/// Removes it, from whoever has it as well. With an option go its tables, questions and answers.
fn Site::billable_destroy(self : Site, id : Int64) -> Answer raise {
  let billable : @rows.Billable = find(self.db, id)
  ignore(
    self.db.transaction(() => destroy(self.db, "billables", [billable.id])),
  )
  self.redirect(
    self.prices_path(),
    status=303,
    notice="\{billable.name} was successfully removed.",
  )
}

///|
/// A package's page of who could have it, by studio.
fn Site::package_people(self : Site, page : Page, id : Int64) -> Page raise {
  let billable : @rows.Billable = find(self.db, id)
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "JOIN studios ON studios.id = people.studio_id WHERE people.type = ? ORDER BY studios.name, people.name, people.id",
    [@db.opt_text(billable.type_)],
  )
  page.showing(billable_people(self, billable, people, directory(self.db)))
}

///|
/// Gives a package to those checked, and takes it from those who aren't.
fn Site::give_package(
  self : Site,
  id : Int64,
  params : @web.Params,
) -> Answer raise {
  let billable : @rows.Billable = find(self.db, id)
  let boxes : @web.Fields = params.under("person")
  let mut what : String? = None
  let mut count = 0
  self.db.transaction(() => {
    for key in boxes.keys() {
      let was : @rows.Person = find(self.db, id_of(key))
      let had = was.package_id == Some(id)
      let (now, done) = match boxes.text(key) {
        Some("1") if !had =>
          (
            Some(id),
            if was.package_id is None {
              "added to"
            } else {
              "changed in"
            },
          )
        Some("0") if had => (None, "removed from")
        _ => continue
      }
      self.drop_included(was, now)
      ignore(@rows.update(self.db, was, { ..was, package_id: now, }))
      count += 1
      what = match what {
        None => Some(done)
        Some(before) if before == done => Some(done)
        _ => Some("changed in")
      }
    }
  })
  match what {
    None => self.redirect(self.prices_path())
    Some(what) => {
      let who = billable.type_.unwrap_or("").to_lower()
      self.redirect(
        self.prices_path(),
        notice="\{count} \{if count == 1 { who } else { plural(who) }} \{what} \{billable.name} package",
      )
    }
  }
}

///|
/// More than one of a type, as Rails has it.
fn plural(type_ : String) -> String {
  "\{type_}s"
}

///|
/// Who doesn't have a package, or an option by itself or in a package.
const WITHOUT = "WHERE id <> 0 AND NOT EXISTS (SELECT 1 FROM package_includes i WHERE i.option_id = ?1 AND i.package_id = people.package_id) AND id NOT IN (SELECT person_id FROM person_options WHERE option_id = ?1)"

///|
fn Site::missing_people(self : Site, page : Page, id : Int64) -> Page raise {
  let billable : @rows.Billable = find(self.db, id)
  let (title, people) = if is_option(billable) {
    (
      "NOT \{billable.name}",
      @rows.select(self.db, "\{WITHOUT} ORDER BY id", [Integer(id)]),
    )
  } else {
    let type_ = billable.type_.unwrap_or("")
    (
      "\{plural(type_)} NOT \{billable.name}",
      @rows.select(
        self.db,
        "WHERE type = ? AND package_id IS NOT ? ORDER BY id",
        [Text(type_), Integer(id)],
      ),
    )
  }
  self.people_named(page, title, people)
}

///|
/// Gives the next age prices of its own, the event's to start with.
fn Site::add_discount(self : Site) -> Answer raise {
  let age = self.db
    .value(
      "SELECT min(id) FROM ages WHERE id NOT IN (SELECT age_id FROM age_costs)",
      [],
    )
    .int()
  if age is Some(age_id) {
    let event = self.event()
    let new : @rows.AgeCost = {
      ..@rows.Row::blank(),
      age_id,
      heat_cost: event.heat_cost,
      solo_cost: event.solo_cost,
      multi_cost: event.multi_cost,
    }
    ignore(@rows.insert(self.db, new))
  }
  self.redirect("\{self.prices_path()}#age-costs")
}

///|
/// Saves the ages' prices. One with all of them blank goes.
fn Site::save_discounts(self : Site, params : @web.Params) -> Answer raise {
  let form = params.expect("age")
  let costs : Map[Int64, @web.Fields] = Map([])
  for key in form.keys() {
    let row = form.under(key)
    if ["heat_cost", "solo_cost", "multi_cost"]
      .iter()
      .any(f => !blank(row.text(f))) {
      let age : @rows.Age = find(
        self.db,
        row.text("age_id").bind(@web.cast_int).unwrap_or(0),
      )
      costs[age.id] = row
    }
  }
  self.db.transaction(() => {
    let had : Array[@rows.AgeCost] = @rows.select(self.db, "ORDER BY id", [])
    ignore(
      destroy(
        self.db,
        "age_costs",
        had.filter(c => !costs.contains(c.age_id)).map(c => c.id),
      ),
    )
    for age_id, row in costs {
      let was = had.iter().find_first(c => c.age_id == age_id)
      let price = field => @db.cast_money(row.text(field).unwrap_or(""))
      let now : @rows.AgeCost = {
        ..was.unwrap_or(@rows.Row::blank()),
        age_id,
        heat_cost: price("heat_cost"),
        solo_cost: price("solo_cost"),
        multi_cost: price("multi_cost"),
      }
      match was {
        Some(was) => ignore(@rows.update(self.db, was, now))
        None => ignore(@rows.insert(self.db, now))
      }
    }
  })
  self.redirect("\{self.prices_path()}#age-costs")
}
