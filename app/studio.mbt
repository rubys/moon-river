///|
fn[T : @rows.Row] find(db : @db.Db, id : Int64) -> T raise {
  match @rows.by_id(db, id) {
    Some(row) => row
    None => raise NotFound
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
fn change_studio(
  studio : @rows.Studio,
  form : @web.Fields,
  clears~ : Bool,
) -> @rows.Studio {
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
    ..studio,
    name: form.text("name").map(@web.strip).unwrap_or(studio.name),
    ballroom: match form.text("ballroom") {
      None => studio.ballroom
      room => room
    },
    heat_cost: cost("heat_cost", studio.heat_cost, own),
    solo_cost: cost("solo_cost", studio.solo_cost, own),
    multi_cost: cost("multi_cost", studio.multi_cost, own),
    student_registration_cost: cost(
      "student_registration_cost",
      studio.student_registration_cost,
      true,
    ),
    student_heat_cost: cost(
      "student_heat_cost",
      studio.student_heat_cost,
      student,
    ),
    student_solo_cost: cost(
      "student_solo_cost",
      studio.student_solo_cost,
      student,
    ),
    student_multi_cost: cost(
      "student_multi_cost",
      studio.student_multi_cost,
      student,
    ),
    default_student_package_id: form
    .int("default_student_package_id")
    .unwrap_or(studio.default_student_package_id),
  }
}

///|
/// Why it can't be saved, if it can't. Names are trimmed when
/// they're looked up as well as when they're saved; a few old events have some that never were.
fn studio_errors(
  studio : @rows.Studio,
  db : @db.Db,
) -> Array[@web.FieldError] raise {
  let errors : Array[@web.FieldError] = []
  if @web.is_blank(studio.name) {
    errors.push({ field: "name", message: "can't be blank", })
  }
  if db.count("SELECT count(*) FROM studios WHERE name = ? AND id IS NOT ?", [
      Text(@web.strip(studio.name)),
      Integer(studio.id),
    ]) >
    0 {
    errors.push({ field: "name", message: "has already been taken", })
  }
  errors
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
    let new : @rows.StudioPair = @rows.Row::blank()
    ignore(@rows.insert(db, { ..new, studio1_id: id, studio2_id: other, }))
  }
}
