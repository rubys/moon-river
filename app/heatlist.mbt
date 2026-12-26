///|
/// A judge's list of heats, with how they like them shown.
priv struct Heatlist {
  judge : @rows.Person
  settings : @rows.Judge
  /// `radio`, `cards`, `emcee` and so on, as the address has it.
  style : String?
  /// Whether couples are shared out among the judges.
  assigned : Bool
  /// Open the help: nothing has been scored.
  help : Bool
  unassigned : Array[Double]
  lines : Array[Line]
  /// This page's own address.
  url : String
}

///|
priv enum Line {
  /// Where a new category starts.
  Heading(String, color~ : String)
  Heat(ListedHeat, color~ : String, incomplete~ : Bool)
}

///|
priv struct ListedHeat {
  id : Int64
  label : String
  heat : Placed
}

///|
/// The judge's settings, or what they are until they choose.
fn judge_settings(db : @db.Db, person : Int64) -> @rows.Judge raise {
  match @rows.first(db, "WHERE person_id = ? ORDER BY id", [Integer(person)]) {
    Some(settings) => settings
    None => { ..@rows.Row::blank(), person_id: person, sort: Some("back"), }
  }
}

///|
fn numbers(
  db : @db.Db,
  sql : String,
  args : Array[@db.Value],
) -> Array[Double] raise {
  db.query(sql, args).filter_map(r => r[0].real())
}

///|
/// One heat for each number: the first of those danced together.
fn listed_heats(db : @db.Db, both : Bool) -> Array[ListedHeat] raise {
  db
  .query(
    (
      #|SELECT h.id, h.number, h.category, h.dance_id, d.name, s.category_override_id, c.name, PRO
      #|FROM heats h JOIN dances d ON d.id = h.dance_id JOIN entries e ON e.id = h.entry_id
      #|  JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id
      #|  LEFT JOIN solos s ON s.heat_id = h.id LEFT JOIN dances c ON c.id = s.combo_dance_id
      #|WHERE h.id IN (SELECT min(id) FROM heats WHERE number >= 1 GROUP BY number) GROUP BY h.id ORDER BY h.number
    ).replace_all(old="PRO", new=PRO),
    [],
  )
  .map(r => {
    let category = r[2].text().unwrap_or("")
    // With open and closed danced together, neither is named.
    let kind = if both && category is ("Open" | "Closed") {
      ""
    } else {
      category
    }
    let combo = match r[6].text() {
      Some(name) => " / \{name}"
      None => ""
    }
    {
      id: r[0].int().unwrap_or(0),
      label: "\{kind} \{r[4].text().unwrap_or("")}\{combo}",
      heat: {
        number: r[1].real().unwrap_or(0),
        category,
        dance: r[3].int().unwrap_or(0),
        own: r[5].int(),
        pro: r[7].bool(),
      },
    }
  })
}

///|
/// The numbers of heats with couples no judge was given.
fn unassigned_heats(db : @db.Db, event : @rows.Event) -> Array[Double] raise {
  // Categories scored as a whole have no scores by heat.
  let by_heat = if event.student_judge_assignments &&
    db.count("SELECT count(*) FROM categories WHERE use_category_scoring", []) >
    0 {
    "AND d.closed_category_id NOT IN (SELECT id FROM categories WHERE use_category_scoring)"
  } else {
    ""
  }
  numbers(
    db,
    "SELECT DISTINCT h.number FROM heats h JOIN dances d ON d.id = h.dance_id WHERE h.category IN ('Open', 'Closed') AND h.number > 0 AND NOT EXISTS (SELECT 1 FROM scores s WHERE s.heat_id = h.id) \{by_heat} ORDER BY h.number",
    [],
  )
}

///|
const SAYS_SOMETHING = "coalesce(s.value, s.comments, s.good, s.bad) IS NOT NULL"

///|
fn Site::heatlist(
  self : Site,
  page : Page,
  id : Int64,
  style : String?,
) -> Page raise {
  let judge : @rows.Person = find(self.db, id)
  let event = self.event()
  let settings = judge_settings(self.db, id)
  let assigned = event.assign_judges != 0 &&
    style != Some("emcee") &&
    self.db.count("SELECT count(*) FROM people WHERE type = 'Judge'", []) > 1
  // How many of each heat's couples this judge has said something about, and how many there are.
  let scored : Map[Double, Int64] = Map([])
  let couples : Map[Double, Int64] = Map([])
  let tally = (into : Map[Double, Int64], sql, args) => {
    for r in self.db.query(sql, args) {
      into[r[0].real().unwrap_or(0)] = r[1].int().unwrap_or(0)
    }
  }
  tally(
    scored,
    "SELECT h.number, count(*) FROM scores s JOIN heats h ON h.id = s.heat_id WHERE s.judge_id = ? AND \{SAYS_SOMETHING} GROUP BY 1",
    [Integer(id)],
  )
  tally(couples, "SELECT number, count(*) FROM heats GROUP BY 1", [])
  // Heats with something still to score.
  let by_assignment = assigned &&
    self.db.count("SELECT count(*) FROM scores WHERE judge_id = ?", [
      Integer(id),
    ]) >
    0
  let empty = if by_assignment {
    [
      ..numbers(
        self.db,
        "SELECT DISTINCT h.number FROM scores s JOIN heats h ON h.id = s.heat_id WHERE s.judge_id = ? AND coalesce(s.value, s.good, s.bad) IS NULL",
        [Integer(id)],
      ),
      ..numbers(
        self.db,
        "SELECT h.number FROM solos s JOIN heats h ON h.id = s.heat_id",
        [],
      ).filter(n => !scored.contains(n)),
    ]
  } else {
    []
  }
  let unassigned = if assigned { unassigned_heats(self.db, event) } else { [] }
  let solos = downcase(settings.review_solos)
  let agenda = agenda(self.db)
  let lines = []
  let mut last = None
  for listed in listed_heats(self.db, event.heat_range_cat == Some(1)) {
    let n = listed.heat.number
    let some_scored = scored_here(scored, n)
    let missed = if by_assignment {
      empty.contains(n)
    } else {
      !some_scored || scored.get(n) != couples.get(n)
    }
    let color = done => {
      if unassigned.contains(n) {
        "red-500"
      } else if done {
        "slate-400"
      } else {
        "black"
      }
    }
    let place = agenda.place(listed.heat)
    if place != last {
      lines.push(
        Heading(
          place.map(p => p.name).unwrap_or("Uncategorized"),
          color=color(some_scored),
        ),
      )
      last = place
    }
    if listed.heat.category == "Solo" && !reviews(solos, n) {
      continue
    }
    lines.push(
      Heat(
        listed,
        color=color(some_scored || !missed),
        incomplete=missed && some_scored,
      ),
    )
  }
  page.showing(
    heatlist(self, page, {
      judge,
      settings,
      style,
      assigned,
      help: style != Some("emcee") && scored.is_empty(),
      unassigned,
      lines,
      url: "\{page.origin}\{self.heatlist_path(id, style, sort?=settings.sort)}",
    }),
  )
}

///|
/// showcase looks a whole number up as an integer among decimals and never finds it, so only
/// heats such as 12.5 show that they've been scored. This does the same, to match.
fn scored_here(scored : Map[Double, Int64], number : Double) -> Bool {
  !is_whole(number) && scored.contains(number)
}

///|
/// Whether a judge who takes `which` solos (`none`, `even`, `odd`, or else all) has this one.
fn reviews(which : String, number : Double) -> Bool {
  let odd = number.to_int64() % 2 != 0
  match which {
    "none" => false
    "even" => !odd
    "odd" => odd
    _ => true
  }
}

///|
/// The heat list's address as a QR code, for a judge to open on their own device.
fn Site::heatlist_qrcode(
  self : Site,
  page : Page,
  id : Int64,
  style : String?,
) -> Answer raise {
  let _ : @rows.Person = find(self.db, id)
  let style = style.unwrap_or("radio")
  guard @qr.encode("\{page.origin}\{self.heatlist_path(id, Some(style))}")
    is Some(code) else {
    raise @web.BadRequest("too long for a QR code")
  }
  {
    response: {
      status: 200,
      headers: [
        ("Content-Type", "image/svg+xml; charset=utf-8"),
        ("Cache-Control", "public, max-age=31536000, immutable"),
      ],
      body: code.svg(),
    },
    broadcasts: [],
  }
}

///|
/// Changes one of the judge's settings and goes back to the list.
fn Site::judge_setting(
  self : Site,
  id : Int64,
  style : String?,
  change : (@rows.Judge) -> @rows.Judge,
) -> Answer raise {
  let _ : @rows.Person = match @rows.by_id(self.db, id) {
    Some(person) => person
    None => raise Invalid("There's no such judge.")
  }
  self.db.transaction(() => {
    let was : @rows.Judge = match
      @rows.first(self.db, "WHERE person_id = ? ORDER BY id", [Integer(id)]) {
      Some(was) => was
      None => {
        let new : @rows.Judge = @rows.Row::blank()
        find(self.db, @rows.insert(self.db, { ..new, person_id: id, }))
      }
    }
    ignore(@rows.update(self.db, was, change(was)))
  })
  let style = if style is Some("" | "radio") { None } else { style }
  self.redirect(self.heatlist_path(id, style))
}
