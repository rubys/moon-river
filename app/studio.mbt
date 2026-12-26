///|
/// A studio: a row of `studios`, without its id and times.
#derive(Eq)
priv struct Studio {
  name : String
  ballroom : String?
  heat_cost : @db.Money?
  solo_cost : @db.Money?
  multi_cost : @db.Money?
  student_registration_cost : @db.Money?
  student_heat_cost : @db.Money?
  student_solo_cost : @db.Money?
  student_multi_cost : @db.Money?
  default_student_package_id : Int64?
}

///|
let new_studio : Studio = {
  name: "",
  ballroom: None,
  heat_cost: None,
  solo_cost: None,
  multi_cost: None,
  student_registration_cost: None,
  student_heat_cost: None,
  student_solo_cost: None,
  student_multi_cost: None,
  default_student_package_id: None,
}

///|
/// Its columns, in the order both functions below use.
let studio_columns : Array[String] = [
  "name", "ballroom", "heat_cost", "solo_cost", "multi_cost", "student_registration_cost",
  "student_heat_cost", "student_solo_cost", "student_multi_cost", "default_student_package_id",
]

///|
fn Studio::values(self : Studio) -> Array[@db.Value] {
  [
    Text(self.name),
    @db.opt_text(self.ballroom),
    @db.opt_money(self.heat_cost),
    @db.opt_money(self.solo_cost),
    @db.opt_money(self.multi_cost),
    @db.opt_money(self.student_registration_cost),
    @db.opt_money(self.student_heat_cost),
    @db.opt_money(self.student_solo_cost),
    @db.opt_money(self.student_multi_cost),
    @db.opt_int(self.default_student_package_id),
  ]
}

///|
fn find_studio(db : @db.Db, id : Int64) -> Studio raise {
  match
    db.query("SELECT \{studio_columns.join(", ")} FROM studios WHERE id = ?", [
      Integer(id),
    ]) {
    [
      [
        name,
        room,
        heat,
        solo,
        multi,
        registration,
        s_heat,
        s_solo,
        s_multi,
        pack,
      ],
      ..,
    ] =>
      {
        name: name.text().unwrap_or(""),
        ballroom: room.text(),
        heat_cost: heat.money(),
        solo_cost: solo.money(),
        multi_cost: multi.money(),
        student_registration_cost: registration.money(),
        student_heat_cost: s_heat.money(),
        student_solo_cost: s_solo.money(),
        student_multi_cost: s_multi.money(),
        default_student_package_id: pack.int(),
      }
    _ => raise NotFound
  }
}

///|
/// A studio by id and name.
priv struct Named {
  id : Int64
  name : String
}

///|
fn named(rows : Array[Array[@db.Value]]) -> Array[Named] {
  rows.map(r => {
    id: r[0].int().unwrap_or(0),
    name: r[1].text().unwrap_or(""),
  })
}

///|
/// The studios whose students may dance with this one's.
fn pairs(db : @db.Db, id : Int64) -> Array[Named] raise {
  named(
    db.query(
      "SELECT id, name FROM studios WHERE id IN (SELECT studio1_id FROM studio_pairs WHERE studio2_id = ?1 UNION SELECT studio2_id FROM studio_pairs WHERE studio1_id = ?1) ORDER BY name, id",
      [Integer(id)],
    ),
  )
}

///|
/// What a form changes, over what's there: a field it didn't have stays as it was. `clears`: its
/// unchecked "override" boxes clear the prices under them. (showcase doesn't do that for a new
/// studio.)
fn Studio::change(self : Studio, form : @web.Fields, clears~ : Bool) -> Studio {
  let own = !(clears && form.text("cost_override") == Some("0"))
  let student = !(clears && form.text("student_cost_override") == Some("0"))
  let cost = (name, was : @db.Money?, kept) => {
    if !kept {
      None
    } else {
      match form.text(name) {
        Some(typed) => @db.cast_money(typed)
        None => was
      }
    }
  }
  {
    name: form.text("name").map(@web.strip).unwrap_or(self.name),
    ballroom: match form.text("ballroom") {
      None => self.ballroom
      room => room
    },
    heat_cost: cost("heat_cost", self.heat_cost, own),
    solo_cost: cost("solo_cost", self.solo_cost, own),
    multi_cost: cost("multi_cost", self.multi_cost, own),
    student_registration_cost: cost(
      "student_registration_cost",
      self.student_registration_cost,
      true,
    ),
    student_heat_cost: cost(
      "student_heat_cost",
      self.student_heat_cost,
      student,
    ),
    student_solo_cost: cost(
      "student_solo_cost",
      self.student_solo_cost,
      student,
    ),
    student_multi_cost: cost(
      "student_multi_cost",
      self.student_multi_cost,
      student,
    ),
    default_student_package_id: form
    .int("default_student_package_id")
    .unwrap_or(self.default_student_package_id),
  }
}

///|
/// Why it can't be saved, if it can't. `id` is its own, if it has one yet. Names are trimmed when
/// they're looked up as well as when they're saved; a few old events have some that never were.
fn Studio::errors(
  self : Studio,
  db : @db.Db,
  id : Int64?,
) -> Array[@web.FieldError] raise {
  let errors : Array[@web.FieldError] = []
  if @web.is_blank(self.name) {
    errors.push({ field: "name", message: "can't be blank", })
  }
  if db.count("SELECT count(*) FROM studios WHERE name = ? AND id IS NOT ?", [
      Text(@web.strip(self.name)),
      @db.opt_int(id),
    ]) >
    0 {
    errors.push({ field: "name", message: "has already been taken", })
  }
  errors
}

///|
fn Studio::insert(self : Studio, db : @db.Db) -> Int64 raise {
  let now = @db.Text((db.now)())
  db.exec(
    "INSERT INTO studios (\{studio_columns.join(", ")}, created_at, updated_at) VALUES (\{Array::make(studio_columns.length() + 2, "?").join(", ")})",
    [..self.values(), now, now],
  )
  db.count("SELECT last_insert_rowid()", [])
}

///|
/// Saves what changed; if nothing did, the row's time stays too.
fn Studio::update(
  self : Studio,
  db : @db.Db,
  id : Int64,
  was : Studio,
) -> Unit raise {
  if self != was {
    db.exec(
      "UPDATE studios SET \{studio_columns.map(c => "\{c} = ?").join(", ")}, updated_at = ? WHERE id = ?",
      [..self.values(), Text((db.now)()), Integer(id)],
    )
  }
}

///|
/// Pairs a studio with the one named, unless there's none or they're paired.
fn add_pair(db : @db.Db, id : Int64, name : String?) -> Unit raise {
  guard name is Some(name) else { return }
  guard db.value("SELECT id FROM studios WHERE name = ? LIMIT 1", [
      Text(@web.strip(name)),
    ])
    is Integer(other) else {
    return
  }
  if !pairs(db, id).iter().any(p => p.id == other) {
    let now = @db.Text((db.now)())
    db.exec(
      "INSERT INTO studio_pairs (studio1_id, studio2_id, created_at, updated_at) VALUES (?, ?, ?, ?)",
      [Integer(id), Integer(other), now, now],
    )
  }
}
