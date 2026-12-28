// The smaller things to print: guest passes, tables, staff, answers, and what the DJ plays.

///|
fn text_list(list : Array[String]) -> Json {
  Json::array(list.map(text => Json::string(text)))
}

///|
/// `Object#presence`, of text.
fn present(text : String?) -> Json {
  if blank(text) {
    Json::null()
  } else {
    json_text(text)
  }
}

///|
fn seated(people : Array[Diner]) -> Json {
  Json::array(
    people.map(p => {
      let shown : Json = { "name": p.name, "type": p.type_ }
      shown
    }),
  )
}

///|
fn Laid::position_json(self : Laid) -> Json {
  match self.spot() {
    Some((row, col)) => Json::string("Row \{row}, column \{col}")
    None => Json::null()
  }
}

///|
fn seated_by_studio(people : Array[Diner]) -> Json {
  Json::array(
    by_studio(people)
    .filter(group => group[0].studio != "")
    .map(group => {
      let shown : Json = { "name": group[0].studio, "people": seated(group) }
      shown
    }),
  )
}

///|
/// Who sits where, by table, with what's to be checked and who has no table.
fn Site::print_tables(self : Site, papersize : String?) -> Answer raise {
  let lists = self
    .laid_out()
    .map(list => {
      let issues = list.issues.map(issue => {
        match issue {
          Apart(studio, numbers) =>
            "\{studio} has tables that aren't together: \{numbers}"
          Far(one, two, steps) =>
            "\{one} and \{two} aren't next to each other (distance: \{steps})"
        }
      })
      let tables = list.tables.map(t => {
        let shown : Json = {
          "number": json_int(t.table.number),
          "position": t.position_json(),
          "studios": seated_by_studio(t.people),
        }
        shown
      })
      let shown : Json = {
        "title": list.title,
        "issues": text_list(issues),
        "waiting": seated_by_studio(list.waiting),
        "tables": Json::array(tables),
      }
      shown
    })
  self.print("tables", papersize, { "lists": Json::array(lists) })
}

///|
/// Which tables each studio has.
fn Site::print_tables_by_studio(
  self : Site,
  papersize : String?,
) -> Answer raise {
  let lists = self
    .laid_out()
    .filter_map(list => {
      let studios = seats_by_studio(list.tables)
      if studios.is_empty() {
        return None
      }
      let tables = list.tables
        .filter(t => !t.people.is_empty())
        .map(t => {
          let shown : Json = {
            "number": json_int(t.table.number),
            "studios": text_list(t.studios()),
          }
          shown
        })
      let studios = studios.map(studio => {
        let tables = studio.tables.map(at => {
          let shown : Json = {
            "number": json_int(at.0.table.number),
            "position": at.0.position_json(),
            "people": seated(at.1),
          }
          shown
        })
        let shown : Json = {
          "name": studio.name,
          "tables": Json::array(tables),
        }
        shown
      })
      let shown : Json = {
        "title": list.title,
        "tables": Json::array(tables),
        "studios": Json::array(studios),
      }
      Some(shown)
    })
  self.print("tables-by-studio", papersize, { "lists": Json::array(lists) })
}

///|
/// The professionals, and the event's own staff.
fn Site::print_staff(
  self : Site,
  papersize : String?,
  sort : String?,
) -> Answer raise {
  let studios = names_by_id(self.db, "SELECT id, name FROM studios", [])
  let professionals = sorted_people(
    self.db,
    "WHERE people.type = 'Professional'",
    [],
    sort,
  ).map(p => {
    let shown : Json = {
      "name": p.name,
      "studio": json_text(p.studio_id.bind(id => studios.get(id))),
      "back": json_int(p.back),
    }
    shown
  })
  let studio : @rows.Studio = find(self.db, 0)
  let staff = sorted_people(
    self.db,
    "WHERE people.studio_id = 0",
    [],
    Some("name"),
  ).map(p => {
    let shown : Json = { "name": p.name, "role": json_text(p.type_) }
    shown
  })
  self.print("staff", papersize, {
    "professionals": Json::array(professionals),
    "staff": Json::array(staff),
    "title": Json::string(studio.name),
  })
}

///|
/// Passes for guests, to cut apart.
fn Site::guest_passes(self : Site, papersize : String?) -> Answer raise {
  let packages = names_by_id(self.db, "SELECT id, name FROM billables", [])
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE type = 'Guest' ORDER BY name",
    [],
  )
  let people = people.map(p => {
    let shown : Json = {
      "name": display_name(p.name),
      "package": json_text(p.package_id.bind(id => packages.get(id))),
    }
    shown
  })
  self.print("guest-passes", papersize, { "people": Json::array(people) })
}

///|
/// What someone answered to a question.
priv struct Answered {
  person : Int64
  name : String
  studio : String?
  answer : String?
}

///|
/// An option with its questions, and what people answered to each.
priv struct Questioned {
  option : @rows.Billable
  questions : Array[(@rows.Question, Array[Answered])]
}

///|
fn Site::asked(self : Site) -> Array[Questioned] raise {
  let options : Array[@rows.Billable] = @rows.select(
    self.db,
    "WHERE type = 'Option' AND id IN (SELECT billable_id FROM questions) ORDER BY \"order\"",
    [],
  )
  options.map(option => {
    let questions : Array[@rows.Question] = @rows.select(
      self.db,
      "WHERE billable_id = ? ORDER BY \"order\"",
      [Integer(option.id)],
    )
    let questions = questions.map(question => {
      let answers = self.db.query(
        "SELECT p.id, p.name, s.name, a.answer_value FROM answers a JOIN people p ON p.id = a.person_id LEFT JOIN studios s ON s.id = p.studio_id WHERE a.question_id = ? ORDER BY p.name",
        [Integer(question.id)],
      )
      let answers = answers.map(r => {
        let given : Answered = {
          person: r[0].int().unwrap_or(0),
          name: r[1].text().unwrap_or(""),
          studio: r[2].text(),
          answer: r[3].text(),
        }
        given
      })
      (question, answers)
    })
    { option, questions, }
  })
}

///|
fn Site::answers(self : Site, page : Page) -> Page raise {
  page.showing(answers_page(self, page.notice, self.asked()))
}

///|
/// What people answered to the questions about options, and how many gave each answer where there's a choice.
fn Site::print_answers(self : Site, papersize : String?) -> Answer raise {
  let shown = []
  for x in self.asked() {
    let option = x.option
    let asked : Array[Json] = []
    for x in x.questions {
      let (question, answers) = x
      let counts : Map[String, Int32] = Map([])
      let choice = question.question_type == "radio"
      if choice {
        let choices = @json.parse(question.choices.unwrap_or("[]")) catch {
          _ => Json::null()
        }
        if choices is Array(choices) {
          for c in choices {
            if c is String(c) {
              counts[c] = 0
            }
          }
        }
      }
      let given : Array[Json] = []
      for one in answers {
        let answer = one.answer
        if choice && !blank(answer) && answer is Some(answer) {
          counts[answer] = counts.get(answer).unwrap_or(0) + 1
        }
        given.push({
          "name": Json::string(one.name),
          "studio": json_text(one.studio),
          "answer": present(answer),
        })
      }
      let counts = counts
        .to_array()
        .map(x => {
          let shown : Json = {
            "choice": x.0,
            "count": Json::number(x.1.to_double()),
          }
          shown
        })
      asked.push({
        "text": question.question_text,
        "counts": Json::array(counts),
        "answers": Json::array(given),
      })
    }
    let one : Json = { "name": option.name, "questions": Json::array(asked) }
    shown.push(one)
  }
  self.print("answers", papersize, { "options": Json::array(shown) })
}

///|
/// What to play for each heat, in the order they're danced.
fn Site::print_dance_list(self : Site, papersize : String?) -> Answer raise {
  let event = self.event()
  let agenda = agenda(self.db)
  let multis : Array[@rows.Multi] = @rows.select(self.db, "ORDER BY id", [])
  let (heats, _) = couples(self.db, "number >= 1", [])
  let numbers : Map[Double, Array[Couple]] = Map([])
  for c in heats {
    numbers.get_or_init(c.number(), () => []).push(c)
  }
  let numbers = numbers.to_array()
  numbers.sort_by((a, b) => a.0.compare(b.0))
  let sections : Array[(String?, Array[Json])] = []
  for x in numbers {
    let (number, heats) = x
    let title = agenda.place(heats[0].placed()).map(p => p.name)
    let rows = agenda.to_play(event, multis, number, heats)
    match sections.last() {
      Some(section) if section.0 == title => section.1.append(rows)
      _ => sections.push((title, rows))
    }
  }
  let sections = sections.map(section => {
    let shown : Json = {
      "title": json_text(section.0),
      "rows": Json::array(section.1),
    }
    shown
  })
  self.print("dance-list", papersize, { "sections": Json::array(sections) })
}

///|
fn Agenda::to_play(
  self : Agenda,
  event : @rows.Event,
  multis : Array[@rows.Multi],
  number : Double,
  heats : Array[Couple],
) -> Array[Json] {
  let name = id => self.dances.get(id).map(d => d.name).unwrap_or("")
  let row = (
    part : String?,
    kind : String?,
    play : String,
    of : String?,
    song : String?,
  ) => {
    let shown : Json = {
      "number": number_text(number),
      "part": json_text(part),
      "kind": json_text(kind),
      "play": play,
      "of": json_text(of),
      "song": json_text(song),
    }
    shown
  }
  if heats[0].solo is Some(_) {
    return heats.map(c => {
      let combo = c.solo.bind(s => s.combo_dance_id).map(name)
      let song = [c.solo.bind(s => s.song), c.solo.bind(s => s.artist)].filter_map(text => {
          if blank(text) {
            None
          } else {
            text
          }
        },
      )
      row(
        None,
        c.heat.category,
        [Some(name(c.heat.dance_id)), combo].filter_map(n => n).join(" / "),
        None,
        if song.is_empty() {
          None
        } else {
          Some(song.join(" - "))
        },
      )
    })
  }
  let unique = (list : Array[String]) => {
    let seen : Array[String] = []
    for x in list {
      if !seen.contains(x) {
        seen.push(x)
      }
    }
    seen
  }
  // What nobody tells apart isn't told apart here.
  let kinds = unique(heats.filter_map(c => c.heat.category)).filter(kind => {
    event.heat_range_cat != Some(1) || !(kind is ("Open" | "Closed"))
  })
  kinds.sort_by((a, b) => a.lexical_compare(b))
  let kind = if kinds.is_empty() { None } else { Some(kinds.join("/")) }
  let entries : Map[Int64, Map[Int64, Unit]] = Map([])
  for c in heats {
    entries.get_or_init(c.heat.dance_id, () => Map([]))[c.entry.id] = ()
  }
  let dances = entries.keys().filter_map(id => self.dances.get(id)).to_array()
  let names = unique(dances.map(d => d.name)).join(" / ")
  guard kinds.contains("Multi") &&
    dances.iter().filter_map(d => d.heat_length).maximum() is Some(length) else {
    return [row(None, kind, names, None, None)]
  }
  // As few as fit in a final go straight to it.
  let semis = dances.any(d => {
    d.semi_finals &&
    entries.get(d.id).map(e => e.length()).unwrap_or(0) > FINALISTS
  })
  let rounds = if semis {
    [("Semi-final", 0L), ("Final", length)]
  } else {
    [("Dance", 0L)]
  }
  let rows = []
  for round in rounds {
    for slot = 1L; slot <= length; slot = slot + 1 {
      let play = unique(
        dances.filter_map(d => {
          match d.heat_length {
            Some(own) => self.dances_in(multis, d.id, own, round.1 + slot)
            None => Some(d.name)
          }
        }),
      )
      rows.push(
        row(
          Some("\{round.0} \{slot}"),
          kind,
          if play.is_empty() {
            "DJ's choice"
          } else {
            play.join(" / ")
          },
          Some(names),
          None,
        ),
      )
    }
  }
  rows
}
