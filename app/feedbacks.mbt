// The buttons that judges have for feedback, for an event to have its own.

///|
/// A button in the editor, or a place for one.
priv struct FeedbackBox {
  order : Int64
  value : String
  abbr : String
}

///|
/// Without a name there's no button.
fn FeedbackBox::used(self : FeedbackBox) -> Bool {
  !@web.is_blank(self.value) || !@web.is_blank(self.abbr)
}

///|
/// The event's buttons, or else the usual ones, and empty places to the end of the row after.
fn Site::feedback_boxes(self : Site) -> Array[FeedbackBox] raise {
  let own : Array[@rows.Feedback] = @rows.select(self.db, "ORDER BY id", [])
  let boxes : Array[FeedbackBox] = if own.is_empty() {
    usual_feedback(self.event()).mapi((i, s) => {
      order: i.to_int64() + 1,
      value: s.1,
      abbr: s.0,
    })
  } else {
    own.map(f => {
      order: f.order.unwrap_or(0),
      value: f.value.unwrap_or(""),
      abbr: f.abbr.unwrap_or(""),
    })
  }
  let last = boxes.iter().map(b => b.order).maximum().unwrap_or(0)
  for order = 1L; order <= last / 5 * 5 + 5; {
    if !boxes.any(b => b.order == order) {
      boxes.push({ order, value: "", abbr: "", })
    }
    continue order + 1
  }
  boxes.stable_sort_by((a, b) => a.order.compare(b.order))
  boxes
}

///|
/// Abbreviations that are missing, or that tell nothing apart.
fn unclear(boxes : Array[FeedbackBox]) -> Array[String] {
  let seen = []
  let list = [""]
  for b in boxes.filter(b => b.used()) {
    if seen.contains(b.abbr) {
      list.push(b.abbr)
    }
    seen.push(b.abbr)
  }
  list
}

///|
fn Site::feedbacks_page(self : Site, page : Page) -> Page raise {
  page.showing(feedbacks_page(self, page, self.feedback_boxes()))
}

///|
/// The usual buttons become the event's own, for one of them to be changed.
fn Site::keep_usual_feedback(self : Site) -> Unit raise {
  if self.db.count("SELECT count(*) FROM feedbacks", []) == 0 {
    for b in self.feedback_boxes() {
      if b.used() {
        self.add_feedback(b)
      }
    }
  }
}

///|
fn Site::add_feedback(self : Site, box : FeedbackBox) -> Unit raise {
  let new : @rows.Feedback = @rows.Row::blank()
  let new = {
    ..new,
    order: Some(box.order),
    value: Some(box.value),
    abbr: Some(box.abbr),
  }
  ignore(@rows.insert(self.db, new))
}

///|
/// What's typed for each place, by its number.
fn typed_places(params : @web.Params) -> Array[(Int64, String)] {
  params.fields.filter_map(x => {
    guard !x.0.is_empty() && x.0.iter().all(c => c is ('0'..<='9')) else {
      return None
    }
    @web.cast_int(x.0).map(order => (order, x.1))
  })
}

///|
fn Site::feedback_at(self : Site, order : Int64) -> @rows.Feedback? raise {
  let found : Array[@rows.Feedback] = @rows.select(
    self.db,
    "WHERE \"order\" = ? ORDER BY id LIMIT 1",
    [Integer(order)],
  )
  found.get(0)
}

///|
/// Names, each abbreviated to its capitals when it changes. One that's made blank goes.
fn Site::save_feedback_names(self : Site, params : @web.Params) -> Answer raise {
  self.db.transaction(() => {
    for x in typed_places(params) {
      let (order, value) = x
      let abbr = value
        .iter()
        .filter(c => c is ('A'..<='Z'))
        .map(c => c.to_string())
        .join("")
      match self.feedback_at(order) {
        Some(was) if @web.is_blank(value) =>
          self.db.exec("DELETE FROM feedbacks WHERE id = ?", [Integer(was.id)])
        Some(was) if was.value != Some(value) =>
          ignore(
            @rows.update(self.db, was, {
              ..was,
              value: Some(value),
              abbr: Some(abbr),
            }),
          )
        None if !@web.is_blank(value) =>
          self.add_feedback({ order, value, abbr, })
        _ => ()
      }
    }
  })
  self.redirect(self.feedbacks_path())
}

///|
/// Abbreviations, of buttons that there are.
fn Site::save_feedback_abbrs(self : Site, params : @web.Params) -> Answer raise {
  self.db.transaction(() => {
    self.keep_usual_feedback()
    for x in typed_places(params) {
      if self.feedback_at(x.0) is Some(was) {
        ignore(@rows.update(self.db, was, { ..was, abbr: Some(x.1), }))
      }
    }
  })
  self.redirect(self.feedbacks_path())
}

///|
/// Moves a button to another's place, and those between up or down one. Only buttons move, so an empty place isn't
/// filled: past the last button is the last button's place.
fn Site::feedback_drop(self : Site, request : @web.Request) -> Answer raise {
  let id = name => request.params.get(name).bind(@web.cast_int).unwrap_or(-1)
  let (from, to) = (id("source"), id("target"))
  let boxes = self.feedback_boxes()
  // Rails answers 204 when an action says nothing.
  guard boxes.any(b => b.order == from) && boxes.any(b => b.order == to) else {
    return {
      response: { ..@web.Response::text("", status=204), headers: [], },
      broadcasts: [],
    }
  }
  self.db.transaction(() => {
    self.keep_usual_feedback()
    let (low, high) = if from > to { (to, from) } else { (from, to) }
    let between : Array[@rows.Feedback] = @rows.select(
      self.db,
      "WHERE \"order\" BETWEEN ? AND ? ORDER BY \"order\", id",
      [Integer(low), Integer(high)],
    )
    if between.any(f => f.order == Some(from)) {
      let n = between.length()
      let places = between.map(f => f.order)
      for i, one in between {
        let place = if from > to { (i + 1) % n } else { (i + n - 1) % n }
        ignore(@rows.update(self.db, one, { ..one, order: places[place], }))
      }
    }
  })
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return self.redirect(self.feedbacks_path())
  }
  let update = {
    stream: "",
    action: "replace",
    target: "buttons",
    content: feedbacks_buttons(self, self.feedback_boxes()),
  }
  { response: update.response(), broadcasts: [], }
}

///|
/// Back to the usual buttons.
fn Site::reset_feedbacks(self : Site) -> Answer raise {
  self.db.exec("DELETE FROM feedbacks", [])
  self.redirect(self.feedbacks_path())
}
