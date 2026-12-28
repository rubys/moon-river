///|
/// Saving any of the settings puts these right: no limit is none, and closed heats without open
/// ones are scored as open ones are.
fn put_right(event : @rows.Event) -> @rows.Event {
  {
    ..event,
    dance_limit: if event.dance_limit == Some(0) {
      None
    } else {
      event.dance_limit
    },
    closed_scoring: if event.include_closed && !event.include_open {
      "="
    } else {
      event.closed_scoring
    },
  }
}

///|
/// Saves some of the event's settings: those on the agenda, how many a table seats, how public pages look, or its prices. The others are still
/// showcase's.
fn Site::save_event(self : Site, params : @web.Params) -> Answer raise {
  let form = params.expect("event")
  if params.get("tab") == Some("Categories") {
    self.save_agenda_settings(form)
  } else if form.int("table_size") is Some(table_size) {
    let was = self.event()
    ignore(@rows.update(self.db, was, put_right({ ..was, table_size, })))
    self.redirect(self.tables_path(), notice="Default table size updated.")
  } else if form.text("font_size") is Some(_) {
    self.save_public_pages(form)
  } else {
    self.save_prices(form)
  }
}

///|
/// The settings at the bottom of the agenda. The heats are made again if they go by one that changed.
fn Site::save_agenda_settings(self : Site, form : @web.Fields) -> Answer raise {
  let ours = [
    "heat_length", "solo_length", "max_heat_size", "dance_limit", "heat_range_level",
    "heat_range_age", "heat_range_cat",
  ]
  guard form.keys().iter().all(k => ours.contains(k)) else { raise NotFound }
  let was = self.event()
  let number = (field, was : Int64?) => form.int(field).unwrap_or(was)
  let event = put_right({
    ..was,
    heat_length: number("heat_length", was.heat_length),
    solo_length: number("solo_length", was.solo_length),
    max_heat_size: number("max_heat_size", was.max_heat_size),
    dance_limit: number("dance_limit", was.dance_limit),
    heat_range_level: number("heat_range_level", was.heat_range_level),
    heat_range_age: number("heat_range_age", was.heat_range_age),
    heat_range_cat: number("heat_range_cat", was.heat_range_cat),
  })
  let again = event.max_heat_size != was.max_heat_size ||
    event.heat_range_level != was.heat_range_level ||
    event.heat_range_age != was.heat_range_age ||
    event.heat_range_cat != was.heat_range_cat
  // Both or neither, so that the settings are always those the heats were made with.
  let scored = self.db.transaction(() => {
    ignore(@rows.update(self.db, was, event))
    again && !was.locked && self.schedule()
  })
  let saved = "Event was successfully updated."
  {
    ..self.redirect(
      "\{self.categories_path()}?settings=on",
      notice=if !again {
        saved
      } else if was.locked {
        "\{saved} The agenda is locked, so its heats are as they were."
      } else {
        "\{self.last_heat()} heats generated."
      },
    ),
    broadcasts: if scored {
      [self.score_update()]
    } else {
      []
    },
  }
}
