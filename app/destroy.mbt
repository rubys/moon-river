///|
/// What Rails does to rows that refer to one being destroyed.
priv enum Dependent {
  Destroy
  Nullify
}

///|
/// showcase's `has_many ... dependent:` declarations, for a studio and all below it.
fn dependents(table : String) -> Array[(String, String, Dependent)] {
  match table {
    "studios" =>
      [
        ("people", "studio_id", Destroy),
        ("entries", "studio_id", Nullify),
        ("studio_pairs", "studio1_id", Destroy),
        ("studio_pairs", "studio2_id", Destroy),
      ]
    "people" =>
      [
        ("people", "exclude_id", Nullify),
        ("people", "invoice_to_id", Nullify),
        ("judges", "person_id", Destroy),
        ("entries", "lead_id", Destroy),
        ("entries", "follow_id", Destroy),
        ("entries", "instructor_id", Nullify),
        ("formations", "person_id", Destroy),
        ("person_options", "person_id", Destroy),
        ("answers", "person_id", Destroy),
        ("scores", "judge_id", Destroy),
        ("payments", "person_id", Destroy),
      ]
    "dances" =>
      [
        ("heats", "dance_id", Destroy),
        ("songs", "dance_id", Destroy),
        ("solos", "combo_dance_id", Nullify),
        ("multis", "parent_id", Destroy),
        ("multis", "dance_id", Destroy),
        ("multi_levels", "dance_id", Destroy),
      ]
    "categories" =>
      [
        ("dances", "open_category_id", Nullify),
        ("dances", "closed_category_id", Nullify),
        ("dances", "solo_category_id", Nullify),
        ("dances", "multi_category_id", Nullify),
        ("dances", "pro_open_category_id", Nullify),
        ("dances", "pro_closed_category_id", Nullify),
        ("dances", "pro_solo_category_id", Nullify),
        ("dances", "pro_multi_category_id", Nullify),
        ("solos", "category_override_id", Nullify),
        ("cat_extensions", "category_id", Destroy),
      ]
    "billables" =>
      [
        ("package_includes", "package_id", Destroy),
        ("package_includes", "option_id", Destroy),
        ("studios", "default_student_package_id", Nullify),
        ("studios", "default_professional_package_id", Nullify),
        ("studios", "default_guest_package_id", Nullify),
        ("people", "package_id", Nullify),
        ("person_options", "option_id", Destroy),
        ("tables", "option_id", Destroy),
        ("questions", "billable_id", Destroy),
      ]
    "tables" =>
      [("people", "table_id", Nullify), ("person_options", "table_id", Nullify)]
    "questions" => [("answers", "question_id", Destroy)]
    "judges" => [("recordings", "judge_id", Destroy)]
    "entries" => [("heats", "entry_id", Destroy)]
    "heats" =>
      [
        ("scores", "heat_id", Destroy),
        ("solos", "heat_id", Destroy),
        ("recordings", "heat_id", Destroy),
      ]
    "solos" => [("formations", "solo_id", Destroy)]
    _ => []
  }
}

///|
/// Destroys rows and everything Rails would with them. Call it in a transaction. Returns whether a
/// score that said something went, which open score pages are told about.
fn destroy(db : @db.Db, table : String, ids : Array[Int64]) -> Bool raise {
  if ids.is_empty() {
    return false
  }
  let list = [@db.Text("[\{ids.map(i => i.to_string()).join(",")}]")]
  let within = "IN (SELECT value FROM json_each(?))"
  let mut scored = false
  for d in dependents(table) {
    let (child, key, what) = d
    match what {
      Nullify =>
        db.exec(
          "UPDATE \{child} SET \{key} = NULL WHERE \{key} \{within}",
          list,
        )
      Destroy => {
        let below = db
          .query("SELECT id FROM \{child} WHERE \{key} \{within}", list)
          .filter_map(r => r[0].int())
        if destroy(db, child, below) {
          scored = true
        }
      }
    }
  }
  if table == "scores" {
    scored = db.count(
        "SELECT count(*) FROM scores WHERE id \{within} AND coalesce(value, comments, good, bad) IS NOT NULL",
        list,
      ) >
      0
  }
  // Its uploaded file's row goes too. The file itself stays: see docs/SHOWCASE.md, Differences.
  let attached = match table {
    "recordings" => Some("Recording")
    "solos" => Some("Solo")
    "songs" => Some("Song")
    _ => None
  }
  if attached is Some(model) {
    db.exec(
      "DELETE FROM active_storage_attachments WHERE record_type = '\{model}' AND record_id \{within}",
      list,
    )
  }
  db.exec("DELETE FROM \{table} WHERE id \{within}", list)
  scored
}

///|
/// Tells open score pages to look again.
fn Site::score_update(self : Site) -> Broadcast {
  {
    stream: "live-scores-\{self.name}",
    action: "replace",
    target: "last-score-update",
    content: @web.element(
      "span",
      [("class", Some("hidden")), ("id", Some("last-score-update"))],
      @web.escaped("\{(self.db.now)()[:19]} UTC"),
    ),
  }
}
