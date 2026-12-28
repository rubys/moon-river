///|
priv struct StudioRow {
  id : Int64
  name : String
  people : Int64
  tables : Array[Int64]
  ballroom : String?
}

///|
fn Site::studios_index(self : Site, page : Page) -> Page raise {
  let event = self.event()
  let tables : Map[Int64, Array[Int64]] = Map([])
  let used : Map[Int64, Unit] = Map([])
  for
    r in self.db.query(
      "SELECT DISTINCT p.studio_id, t.number FROM people p JOIN tables t ON t.id = p.table_id WHERE p.studio_id IS NOT NULL ORDER BY t.number",
      [],
    ) {
    if r is [Integer(studio), Integer(number)] {
      tables.get_or_init(studio, () => []).push(number)
      used[number] = ()
    }
  }
  // Event Staff, which is studio 0, goes last.
  let rows = self.db
    .query(
      "SELECT s.id, s.name, s.ballroom, (SELECT count(*) FROM people p WHERE p.studio_id = s.id) FROM studios s ORDER BY s.id = 0, s.name, s.id",
      [],
    )
    .map(r => {
      let id = r[0].int().unwrap_or(0)
      {
        id,
        name: r[1].text().unwrap_or(""),
        ballroom: r[2].text(),
        people: r[3].int().unwrap_or(0),
        tables: tables.get(id).unwrap_or([]),
      }
    })
  let total = self.db.count(
    "SELECT count(*) FROM people WHERE studio_id IS NOT NULL",
    [],
  )
  page.showing(studios_index(self, page, event, rows, total, used.length()))
}

///|
priv struct Member {
  id : Int64
  name : String
  kind : String
  role : String?
  level : String?
  /// Why the row is coloured, if it is.
  missing : Missing?
}

///|
priv enum Missing {
  Entries
  Package
}

///|
fn Site::studio_members(self : Site, id : Int64) -> Array[Member] raise {
  let offered = "EXISTS (SELECT 1 FROM billables b WHERE b.type = p.type)"
  let members = self.db
    .query(
      (
        #|SELECT p.id, p.name, p.type, p.role, l.name,
        #|  CASE WHEN p.type IN ('Guest', 'Franchisee', 'Studio Staff') THEN p.package_id IS NOT NULL OR NOT OFFERED
        #|    WHEN p.type IN ('Student', 'Professional') THEN
        #|      EXISTS (SELECT 1 FROM formations f WHERE f.person_id = p.id) OR
        #|      EXISTS (SELECT 1 FROM entries e WHERE e.lead_id = p.id) OR
        #|      EXISTS (SELECT 1 FROM entries e WHERE e.follow_id = p.id)
        #|    ELSE 1 END,
        #|  p.package_id IS NOT NULL OR NOT OFFERED
        #|FROM people p LEFT JOIN levels l ON l.id = p.level_id WHERE p.studio_id = ? ORDER BY p.id
      ).replace_all(old="OFFERED", new=offered),
      [Integer(id)],
    )
    .map(r => {
      let name = r[1].text().unwrap_or("")
      let person : Member = {
        id: r[0].int().unwrap_or(0),
        name,
        kind: r[2].text().unwrap_or(""),
        role: r[3].text(),
        level: r[4].text(),
        missing: if !r[5].bool() {
          Some(Entries)
        } else if !r[6].bool() {
          Some(Package)
        } else {
          None
        },
      }
      (downcase(name), person)
    })
  members.sort_by((a, b) => {
    let by_name = a.0.lexical_compare(b.0)
    if by_name != 0 {
      by_name
    } else {
      a.1.id.compare(b.1.id)
    }
  })
  members.map(m => m.1)
}

///|
fn Site::studio_show(self : Site, page : Page, id : Int64) -> Page raise {
  let studio : @rows.Studio = find(self.db, id)
  let seated = self.db.count(
    (
      #|SELECT
      #|  (SELECT count(DISTINCT t.id) FROM tables t JOIN people p ON p.table_id = t.id
      #|    WHERE p.studio_id = ?1 AND t.option_id IS NULL) +
      #|  (SELECT count(DISTINCT t.id) FROM tables t JOIN person_options o ON o.table_id = t.id
      #|    JOIN people p ON p.id = o.person_id WHERE p.studio_id = ?1 AND t.option_id IS NOT NULL)
    ),
    [Integer(id)],
  )
  page.showing(
    studio_show(
      self,
      page,
      id,
      studio.name,
      self.studio_members(id),
      seated > 0,
    ),
  )
}

///|
/// What the form for a studio shows.
priv struct StudioForm {
  id : Int64?
  studio : @rows.Studio
  form : @web.Form
  event : @rows.Event
  pairs : Array[Named]
  /// Studios it could be paired with.
  available : Array[(String, String)]
  own_costs : Bool
  student_costs : Bool
  student_packages : Array[(String, String)]
  professional_packages : Array[(String, String)]
  guest_packages : Array[(String, String)]
  ballrooms : Array[(String, String)]
}

///|
/// Fills in the costs a studio doesn't override, as they'll be charged.
fn Site::studio_form(
  self : Site,
  id : Int64?,
  studio : @rows.Studio,
  errors : Array[@web.FieldError],
) -> StudioForm raise {
  let event = self.event()
  let packages = kind => {
    self.db
    .query(
      "SELECT id, name, price FROM billables WHERE type = ? ORDER BY \"order\", id",
      [@db.Text(kind)],
    )
    .map(r => {
      (r[0].text().unwrap_or(""), r[1].text().unwrap_or(""), r[2].money())
    })
  }
  let options = kind => packages(kind).map(p => (p.0, p.1))
  let or_else = (a : @db.Money?, b) => if a is None { b } else { a }
  let heat = or_else(studio.heat_cost, event.heat_cost)
  let solo = or_else(studio.solo_cost, event.solo_cost)
  let multi = or_else(studio.multi_cost, event.multi_cost)
  let student = packages("Student")
  let registration = match studio.default_student_package_id {
    Some(p) =>
      self.db
      .value("SELECT price FROM billables WHERE id = ?", [Integer(p)])
      .money()
    None => if student is [first, ..] { first.2 } else { None }
  }
  let pairs = match id {
    Some(id) => pairs(self.db, id)
    None => []
  }
  // An edited studio isn't offered itself or its pairs.
  let available = named(
      self.db.query(
        "SELECT id, name FROM studios WHERE name != 'Event Staff' ORDER BY id",
        [],
      ),
    )
    .filter(s => {
      id is None ||
      (s.name != studio.name && !pairs.iter().any(p => p.name == s.name))
    })
    .map(s => (s.name, s.name))
  {
    id,
    form: { model: "studio", errors, },
    event,
    pairs,
    available,
    own_costs: !(studio.heat_cost is None &&
    studio.solo_cost is None &&
    studio.multi_cost is None),
    student_costs: !(studio.student_heat_cost is None &&
    studio.student_solo_cost is None &&
    studio.student_multi_cost is None),
    studio: {
      ..studio,
      heat_cost: heat,
      solo_cost: solo,
      multi_cost: multi,
      student_heat_cost: or_else(studio.student_heat_cost, heat),
      student_solo_cost: or_else(studio.student_solo_cost, solo),
      student_multi_cost: or_else(studio.student_multi_cost, multi),
      student_registration_cost: or_else(
        studio.student_registration_cost,
        registration,
      ),
    },
    student_packages: student.map(p => (p.0, p.1)),
    professional_packages: options("Professional"),
    guest_packages: options("Guest"),
    ballrooms: self.ballroom_options(event),
  }
}

///|
/// A cost as its number field shows it. One that isn't set is 0.00, as in Rails.
fn cost(m : @db.Money?) -> String? {
  Some(m.unwrap_or({ cents: 0, }).plain())
}

///|
fn Site::studio_new(self : Site, page : Page) -> Page raise {
  page.showing(studio_new(self, self.studio_form(None, @rows.Row::blank(), [])))
}

///|
fn Site::studio_edit(self : Site, page : Page, id : Int64) -> Page raise {
  page.showing(
    studio_edit(self, id, self.studio_form(Some(id), find(self.db, id), [])),
  )
}

///|
fn Site::studio_create(
  self : Site,
  page : Page,
  form : @web.Fields,
) -> Answer raise {
  let studio = change_studio(@rows.Row::blank(), form, clears=false)
  let errors = studio_errors(studio, self.db)
  if !errors.is_empty() {
    return page
      .showing(studio_new(self, self.studio_form(None, studio, errors)))
      .answer(self, status=422)
  }
  let id = self.db.transaction(() => {
    let id = @rows.insert(self.db, studio)
    add_pair(self.db, id, form.text("pair"))
    id
  })
  self.redirect(
    self.studio_path(id),
    notice="\{studio.name} was successfully created.",
  )
}

///|
fn Site::studio_update(
  self : Site,
  page : Page,
  id : Int64,
  form : @web.Fields,
) -> Answer raise {
  let was : @rows.Studio = find(self.db, id)
  let studio = change_studio(was, form, clears=true)
  let errors = studio_errors(studio, self.db)
  // As in showcase, the pair is added even if the rest can't be saved.
  self.db.transaction(() => {
    add_pair(self.db, id, form.text("pair"))
    if errors.is_empty() {
      ignore(@rows.update(self.db, was, studio))
    }
  })
  if errors.is_empty() {
    self.redirect(
      self.studio_path(id),
      notice="\{studio.name} was successfully updated.",
    )
  } else {
    page
    .showing(studio_edit(self, id, self.studio_form(Some(id), studio, errors)))
    .answer(self, status=422)
  }
}

///|
fn Site::studio_unpair(self : Site, id : Int64, name : String?) -> Answer raise {
  let _ : @rows.Studio = find(self.db, id)
  match
    pairs(self.db, id)
    .iter()
    .find_first(p => name.map(@web.strip) == Some(p.name)) {
    Some(pair) => {
      self.db.exec(
        "DELETE FROM studio_pairs WHERE (studio1_id = ?1 AND studio2_id = ?2) OR (studio1_id = ?2 AND studio2_id = ?1)",
        [Integer(id), Integer(pair.id)],
      )
      self.redirect(
        self.edit_studio_path(id),
        notice="\{pair.name} was successfully unpaired.",
      )
    }
    // Rails answers 204 when an action says nothing.
    None =>
      {
        response: {
          status: 204,
          headers: [],
          body: "",
          file: None,
          keep: [],
          print: [],
          sent: [],
          instead: "",
          zip: [],
        },
        broadcasts: [],
      }
  }
}

///|
fn Site::studio_destroy(self : Site, id : Int64) -> Answer raise {
  let studio : @rows.Studio = find(self.db, id)
  let scored = self.db.transaction(() => destroy(self.db, "studios", [id]))
  let done = self.redirect(
    self.studios_path(),
    status=303,
    notice="\{studio.name} was successfully removed.",
  )
  { ..done, broadcasts: if scored { [self.score_update()] } else { [] }, }
}
