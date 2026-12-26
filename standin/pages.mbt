///|
/// One judge's page with three heats: enough to try the offline half in a browser until the real
/// judging pages are ported (phase 2), which replace this package.
pub(all) struct Pages {
  store : @scoring.Store
  /// Where the page was drawn, so a test can tell.
  place : String
}

///|
fn heat_key(heat : Int64) -> @scoring.ScoreKey {
  { heat_id: Some(heat), slot: None, person_id: Some(3), }
}

///|
fn Pages::judge_page(
  self : Pages,
  judge : Int64,
) -> @web.Response raise @db.SqlError {
  let rows = StringBuilder()
  for heat in 1L..<=3L {
    let value = match self.store.held_by_key(judge, heat_key(heat)) {
      Some(h) => h.values.value.unwrap_or("")
      None => ""
    }
    rows.write_string(
      "<form method=\"post\" action=\"/judge/\{judge}/score\"><input type=\"hidden\" name=\"heat\" value=\"\{heat}\"><label>Heat \{heat} <input id=\"heat\{heat}\" name=\"value\" value=\"\{@web.escape(value)}\"></label> <button>Save</button></form>\n",
    )
  }
  @web.Response::html(
    @web.Html::raw(
      "<!doctype html><meta charset=\"utf-8\"><title>Judge \{judge}</title><h1>Judge \{judge}</h1><p>Drawn by <b id=\"place\">\{self.place}</b></p>\n\{rows}<script type=\"module\" src=\"/web/page.js\"></script>",
    ),
  )
}

///|
/// A score given, or cleared if left blank.
fn Pages::score(
  self : Pages,
  judge : Int64,
  body : @web.Params,
) -> @web.Response raise {
  let key = heat_key(@string.parse_int64(body.get("heat").unwrap_or("")))
  let value = body.get("value").unwrap_or("")
  let there = self.store.held_by_key(judge, key)
  match there {
    Some(h) if value == "" => self.store.destroy_score(h.id)
    Some(h) =>
      if h.values.value != Some(value) {
        self.store.save_score(h.id, key, { ..h.values, value: Some(value), })
      }
    None =>
      if value != "" {
        self.store.create_score(None, judge, key, {
          value: Some(value),
          good: None,
          bad: None,
          comments: None,
        })
      }
  }
  @web.Response::redirect("/judge/\{judge}", status=303)
}

///|
/// Every request, on the server and in the browser.
pub fn Pages::handle(
  self : Pages,
  meth : String,
  path : String,
  body : String,
) -> @web.Response {
  try {
    match (meth, path.split("/").map(p => p.to_owned()).to_array()) {
      ("GET", ["", "judge", id]) => self.judge_page(@string.parse_int64(id))
      ("POST", ["", "judge", id, "score"]) =>
        self.score(@string.parse_int64(id), {
          fields: @web.parse_query(body),
          files: [],
        })
      ("GET", ["", "judge", _, "data"]) =>
        @web.Response::json(self.store.snapshot())
      ("POST", ["", "judge", id, "changes"]) => {
        let done = self.store.apply_offline_changes(
          @string.parse_int64(id),
          @scoring.read_changes(body),
        )
        @web.Response::json(
          "{\"changed\":\{done.count},\"conflicts\":\{done.conflicts.length()}}",
        )
      }
      _ => @web.Response::text("Not found", status=404)
    }
  } catch {
    e => @web.Response::text("Error: \{e}", status=500)
  }
}
