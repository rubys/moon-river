///|
/// The picture or film behind the counter: its content type and where it's kept.
priv struct Art {
  kind : String
  key : String
  /// `local` if it's on this machine's disk.
  service : String
}

///|
fn Site::art(self : Site) -> Art? raise {
  match
    self.db.query(
      "SELECT content_type, key, service_name FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = a.blob_id WHERE a.name = 'counter_art' AND record_type = 'Event' ORDER BY a.id LIMIT 1",
      [],
    ) {
    [[Text(kind), Text(key), Text(service), ..], ..] if key.length() > 4 &&
      key.iter().all(c => c is ('a'..<='z' | '0'..<='9')) =>
      Some({ kind, key, service, })
    _ => None
  }
}

///|
/// What to put behind the counter, for its address: a picture of an earlier event's, say, is gone.
fn Site::counter_art(self : Site, key : String) -> Answer raise {
  guard self.art() is Some(art) && art.key == key else { raise NotFound }
  if self.cloud is Some(sign) && art.service != "local" {
    return elsewhere(sign("GET", key))
  }
  guard self.storage is Some(storage) && stored(storage, key) is Some(file) else {
    raise NotFound
  }
  {
    response: @web.Response::file(file, art.kind).with_header(
      "Cache-Control", "public, max-age=31536000, immutable",
    ),
    broadcasts: [],
  }
}

///|
/// The heat on the floor, large, for a screen everyone can see (`event#counter`).
fn Site::counter(
  self : Site,
  page : Page,
  layout : String?,
  names : String?,
) -> Page raise {
  let layout = match layout {
    Some(layout) => layout
    None => if blank(names) { "number" } else { "stacked" }
  }
  let event = self.event()
  {
    ..page.showing(
      counter(self, event, self.art(), layout, self.current_heat(event)),
    ),
    main: "mx-0 overflow-hidden",
  }
}

///|
/// The part of the counter that changes.
fn Site::current_heat(self : Site, event : @rows.Event) -> @web.Html raise {
  let changed = self.db.value(
    "SELECT strftime('%s', max(updated_at)) FROM heats",
    [],
  )
  let number = event.current_heat.unwrap_or(0)
  let couples = if number > 0 {
    couples(self.db, "number = ?", [Real(number.to_double())]).0
  } else {
    []
  }
  let dance = match couples {
    [first, ..] => {
      let dance : @rows.Dance? = @rows.by_id(self.db, first.heat.dance_id)
      "\{first.heat.category.unwrap_or("")} \{dance.map(d => d.name).unwrap_or("")}"
    }
    [] => ""
  }
  let key = (c : Couple) => (c.lead.back.unwrap_or(0), c.heat.id)
  couples.sort_by((a, b) => key(a).compare(key(b)))
  current_heat(
    changed.text(),
    number,
    dance,
    couples.map(c => c.on_counter(event)),
  )
}

///|
/// A couple's back number, if it's shown, and names. A solo has everyone on the floor instead.
fn Couple::on_counter(self : Couple, event : @rows.Event) -> (Int64?, String) {
  let solo = self.heat.category == Some("Solo")
  let two = if solo { [self.lead, self.follow] } else { self.names(event) }
  let people = two.filter(p => p.id != 0)
  if solo {
    for m in self.formation {
      if m.0.on_floor {
        people.push(m.1)
      }
    }
  }
  let back = if solo { None } else { self.lead.back }
  (back, people.map(p => display_name(p.name)).join(" & "))
}

///|
/// The emcee has started a heat (`event#start_heat`): every counter shows it.
fn Site::start_heat(self : Site, heat : String?) -> Answer raise {
  let event = self.db.transaction(() => {
    let was = self.event()
    let now = { ..was, current_heat: heat.bind(@web.cast_int), }
    ignore(@rows.update(self.db, was, now))
    now
  })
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
    broadcasts: [self.counter_update(event)],
  }
}

///|
/// Tells the counter, and everything else that shows the heat being danced, what it is now.
fn Site::counter_update(self : Site, event : @rows.Event) -> Broadcast raise {
  {
    stream: "current-heat-\{self.name}",
    action: "replace",
    target: "current-heat",
    content: self.current_heat(event),
  }
}

///|
/// The heat that's on now, for a page that has just joined.
pub fn Site::heat_now(self : Site) -> Broadcast raise {
  self.counter_update(self.event())
}
