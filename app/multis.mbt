///|
/// A multi-dance's form.
priv struct MultiForm {
  id : Int64?
  form : @web.Form
  dance : @rows.Dance
  /// What can be danced in it, and how wide the floor plan of them is.
  dances : Array[@rows.Dance]
  columns : Int64?
  /// The dances chosen, by name, and the number each was given.
  chosen : Map[String, Int64]
  categories : Array[(String, String)]
}

///|
/// Whether dances were given numbers, not only checked.
fn MultiForm::numbered(self : MultiForm) -> Bool {
  self.chosen.values().any(n => n > 1)
}

///|
fn MultiForm::is_chosen(self : MultiForm, dance : @rows.Dance) -> Bool {
  self.chosen.contains(dance.name)
}

///|
/// The price it has of its own. No price and none to pay look the same, as in showcase.
fn MultiForm::price(self : MultiForm) -> String {
  match self.dance.cost_override {
    Some(cost) if cost.cents != 0 => cost.plain()
    _ => ""
  }
}

///|
/// Where a dance is on the floor plan, if they all have a place.
fn place_in_grid(dance : @rows.Dance) -> String? {
  match (dance.row, dance.col) {
    (Some(row), Some(col)) => Some("grid-row:\{row}; grid-column:\{col}")
    _ => None
  }
}

///|
/// The dances that can be part of others. Hidden copies of one, for another part of the agenda, aren't
/// a choice.
fn Site::single_dances(self : Site) -> Array[@rows.Dance] raise {
  @rows.select(
    self.db,
    "WHERE heat_length IS NULL AND \"order\" >= 0 ORDER BY \"order\"",
    [],
  )
}

///|
/// The dances of a multi-dance.
fn Site::children(self : Site, id : Int64) -> Array[@rows.Multi] raise {
  @rows.select(self.db, "WHERE parent_id = ? ORDER BY id", [Integer(id)])
}

///|
fn Site::multi_form(
  self : Site,
  id : Int64?,
  dance : @rows.Dance,
  chosen : Map[String, Int64],
  errors~ : Array[@web.FieldError] = [],
) -> MultiForm raise {
  {
    id,
    form: { model: "dance", errors, },
    dance: { ..dance, heat_length: Some(dance.heat_length.unwrap_or(3)), },
    dances: self.single_dances(),
    columns: self.db.value("SELECT max(col) FROM dances", []).int(),
    chosen,
    categories: self.menu(
      "SELECT id, name FROM categories ORDER BY \"order\"",
      [],
    ),
  }
}

///|
fn Site::multi_new(self : Site, page : Page) -> Page raise {
  // If they've all been put in one category, this one probably is too.
  let used = self.db.query(
    "SELECT DISTINCT multi_category_id FROM dances WHERE multi_category_id IS NOT NULL",
    [],
  )
  let blank : @rows.Dance = @rows.Row::blank()
  let dance = {
    ..blank,
    multi_category_id: if used is [one] {
      one[0].int()
    } else {
      None
    },
  }
  page.showing(multi_page(self, self.multi_form(None, dance, Map([]))))
}

///|
fn Site::multi_edit(self : Site, page : Page, id : Int64) -> Page raise {
  let dance : @rows.Dance = find(self.db, id)
  let names = names_by_id(self.db, "SELECT id, name FROM dances", [])
  let chosen = Map([])
  for child in self.children(id) {
    if names.get(child.dance_id) is Some(name) {
      chosen[name] = child.slot.unwrap_or(0)
    }
  }
  page.showing(multi_page(self, self.multi_form(Some(id), dance, chosen)))
}

///|
/// The multi-dance as the form has it.
fn change_multi(was : @rows.Dance, form : @web.Fields) -> @rows.Dance {
  {
    ..was,
    name: form.text("name").map(@web.strip).unwrap_or(was.name),
    heat_length: form.int("heat_length").unwrap_or(was.heat_length),
    multi_category_id: form
    .int("multi_category_id")
    .unwrap_or(was.multi_category_id),
    cost_override: match form.text("cost_override") {
      Some(typed) => @db.cast_money(typed)
      None => was.cost_override
    },
    semi_finals: match form.text("semi_finals") {
      Some(typed) => !(@web.strip(typed) is ("" | "0" | "f" | "false" | "off"))
      None => was.semi_finals
    },
  }
}

///|
fn Site::dance_errors(
  self : Site,
  dance : @rows.Dance,
) -> Array[@web.FieldError] raise {
  if @web.is_blank(dance.name) {
    return [{ field: "name", message: "can't be blank", }]
  }
  let taken = dance.order.unwrap_or(0) >= 0 &&
    self.db.count(
      "SELECT count(*) FROM dances WHERE name = ? AND \"order\" >= 0 AND id <> ?",
      [Text(dance.name), Integer(dance.id)],
    ) >
    0
  if taken {
    [{ field: "name", message: "already exists", }]
  } else {
    []
  }
}

///|
/// The dances chosen in the form, by name. None: it had none to choose from.
fn chosen_dances(form : @web.Fields) -> Map[String, Int64]? {
  let typed = form.under("multi")
  let names = typed.keys()
  if names.is_empty() {
    return None
  }
  let chosen = Map([])
  for name in names {
    let n = typed.text(name).bind(@web.cast_int).unwrap_or(0)
    if n != 0 {
      chosen[name] = n
    }
  }
  Some(chosen)
}

///|
/// Has a multi-dance be of these dances. Returns whether that's any different.
fn Site::choose_dances(
  self : Site,
  id : Int64,
  chosen : Map[String, Int64],
) -> Bool raise {
  let children = self.children(id)
  let dances = self.single_dances()
  dances.sort_by((a, b) => a.id.compare(b.id))
  let mut changed = false
  for dance in dances {
    let slot = chosen.get(dance.name)
    match (children.iter().find_first(m => m.dance_id == dance.id), slot) {
      (Some(_), None) | (None, None) => ()
      (Some(child), Some(_)) =>
        if @rows.update(self.db, child, { ..child, slot, }) {
          changed = true
        }
      (None, Some(_)) => {
        let blank : @rows.Multi = @rows.Row::blank()
        ignore(
          @rows.insert(self.db, {
            ..blank,
            parent_id: id,
            dance_id: dance.id,
            slot,
          }),
        )
        changed = true
      }
    }
  }
  // Those not chosen, and any hidden copies that were added once.
  let kept = (child : @rows.Multi) => {
    dances.iter().any(d => d.id == child.dance_id && chosen.contains(d.name))
  }
  let gone = children.filter(child => !kept(child))
  ignore(destroy(self.db, "multis", gone.map(m => m.id)))
  changed || !gone.is_empty()
}

///|
fn Site::multi_create(
  self : Site,
  page : Page,
  form : @web.Fields,
) -> Answer raise {
  let dance = change_multi(@rows.Row::blank(), form)
  let last = self.db.value("SELECT max(\"order\") FROM dances", []).int()
  let dance = { ..dance, order: Some(last.unwrap_or(0) + 1), }
  let errors = self.dance_errors(dance)
  let chosen = chosen_dances(form)
  if !errors.is_empty() {
    let form = self.multi_form(None, dance, chosen.unwrap_or(Map([])), errors~)
    return page.showing(multi_page(self, form)).answer(self, status=422)
  }
  self.db.transaction(() => {
    let id = @rows.insert(self.db, dance)
    if chosen is Some(chosen) {
      ignore(self.choose_dances(id, chosen))
    }
  })
  self.redirect(
    self.dances_path(),
    notice="\{dance.name} was successfully created.",
  )
}

///|
/// A part's own value, unless the multi-dance's has just been changed.
fn[T : Eq] changed_to(part : T, old : T, new : T) -> T {
  if old == new {
    part
  } else {
    new
  }
}

///|
/// The hidden dances of a competition that's split.
fn Site::hidden_parts(
  self : Site,
  dance : @rows.Dance,
) -> Array[@rows.Dance] raise {
  if dance.order.unwrap_or(0) < 0 {
    return []
  }
  @rows.select(
    self.db,
    "WHERE name = ? AND \"order\" < 0 AND heat_length IS NOT NULL ORDER BY id",
    [Text(dance.name)],
  )
}

///|
/// Saves a multi-dance. What's changed in it is changed in its parts too.
fn Site::multi_update(
  self : Site,
  page : Page,
  id : Int64,
  form : @web.Fields,
) -> Answer raise {
  let was : @rows.Dance = find(self.db, id)
  let dance = change_multi(was, form)
  let errors = self.dance_errors(dance)
  let chosen = chosen_dances(form)
  if !errors.is_empty() {
    let form = self.multi_form(
      Some(id),
      dance,
      chosen.unwrap_or(Map([])),
      errors~,
    )
    return page.showing(multi_page(self, form)).answer(self, status=422)
  }
  self.db.transaction(() => {
    let parts = self.hidden_parts(was)
    ignore(@rows.update(self.db, was, dance))
    for part in parts {
      ignore(
        @rows.update(self.db, part, {
          ..part,
          name: dance.name,
          heat_length: changed_to(
            part.heat_length,
            was.heat_length,
            dance.heat_length,
          ),
          multi_category_id: changed_to(
            part.multi_category_id,
            was.multi_category_id,
            dance.multi_category_id,
          ),
          cost_override: changed_to(
            part.cost_override,
            was.cost_override,
            dance.cost_override,
          ),
        }),
      )
    }
    if chosen is Some(chosen) && self.choose_dances(id, chosen) {
      let children = self.children(id)
      children.sort_by((a, b) => a.dance_id.compare(b.dance_id))
      for part in parts {
        ignore(
          destroy(self.db, "multis", self.children(part.id).map(m => m.id)),
        )
        for child in children {
          ignore(@rows.insert(self.db, { ..child, id: 0, parent_id: part.id, }))
        }
      }
    }
    // Whether it has semi-finals is the same for all of it, even if it wasn't.
    if !blank(form.text("semi_finals")) {
      self.db.exec(
        "UPDATE dances SET semi_finals = ? WHERE name = ? AND \"order\" < 0",
        [@db.bool(dance.semi_finals), Text(dance.name)],
      )
    }
  })
  self.redirect(
    self.dances_path(),
    notice="\{dance.name} was successfully updated.",
  )
}

///|
/// Removes a multi-dance, its parts, and everyone's heats of it.
fn Site::multi_destroy(self : Site, id : Int64) -> Answer raise {
  let dance : @rows.Dance = find(self.db, id)
  self.remove_dance(dance, self.hidden_parts(dance))
}

///|
fn Site::remove_dance(
  self : Site,
  dance : @rows.Dance,
  copies : Array[@rows.Dance],
) -> Answer raise {
  let scored = self.db.transaction(() => {
    destroy(self.db, "dances", [..copies.map(d => d.id), dance.id])
  })
  {
    ..self.redirect(
      self.dances_path(),
      status=303,
      notice="\{dance.name} was successfully removed.",
    ),
    broadcasts: if scored {
      [self.score_update()]
    } else {
      []
    },
  }
}
