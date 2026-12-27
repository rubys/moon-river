///|
/// Who else is in a formation, as its form lists them.
fn formation_of(form : @web.Fields) -> Array[Int64] {
  let named = form.under("formation")
  let keys = named.keys()
  let place = key => @web.cast_int(key).unwrap_or(0)
  keys.stable_sort_by((a, b) => place(a).compare(place(b)))
  keys.map(key => named.int(key).unwrap_or(None).unwrap_or(0))
}

///|
/// What a formation can be entered with that has the id 0: nobody, and the level and age for all of them.
/// They're added when they're first used.
fn Site::everyone(self : Site, entry : @rows.Entry) -> Unit raise {
  let missing = table => {
    self.db.count("SELECT count(*) FROM \{table} WHERE id = 0", []) == 0
  }
  let now = @db.Text((self.db.now)())
  if (entry.lead_id == 0 || entry.follow_id == 0) && missing("people") {
    self.db.exec(
      "INSERT INTO people (id, name, type, role, studio_id, created_at, updated_at) VALUES (0, 'Nobody', 'Placeholder', 'both', 0, ?1, ?1)",
      [now],
    )
  }
  if entry.level_id == 0 && missing("levels") {
    self.db.exec(
      "INSERT INTO levels (id, name, created_at, updated_at) VALUES (0, 'All Levels', ?1, ?1)",
      [now],
    )
  }
  if entry.age_id == 0 && missing("ages") {
    self.db.exec(
      "INSERT INTO ages (id, category, description, created_at, updated_at) VALUES (0, '*', 'All Ages', ?1, ?1)",
      [now],
    )
  }
}

///|
/// A heat's number, as it's typed.
fn cast_number(typed : String) -> Double? {
  if @web.is_blank(typed) {
    return None
  }
  let start = String::from_iter(
    @web.strip(typed).iter().take_while(c => c is ('0'..<='9' | '.' | '-')),
  )
  Some(@string.parse_double(start) catch { _ => 0 })
}

///|
/// The solo's dance, song and category from its form. `usual`: the category its dance is in anyway.
fn Site::change_solo(
  self : Site,
  solo : @rows.Solo,
  form : @web.Fields,
  usual : Int64?,
) -> @rows.Solo raise {
  let there = (id : Int64?, table : String) => {
    if id is Some(id) &&
      self.db.count("SELECT count(*) FROM \{table} WHERE id = ?", [Integer(id)]) ==
      0 {
      raise NotFound
    }
    id
  }
  {
    ..solo,
    song: match form.text("song") {
      None => solo.song
      song => song
    },
    artist: match form.text("artist") {
      None => solo.artist
      artist => artist
    },
    combo_dance_id: match form.int("combo_dance_id") {
      None => solo.combo_dance_id
      Some(id) => there(id, "dances")
    },
    category_override_id: match form.int("category_override_id") {
      None => solo.category_override_id
      // Where it would be anyway isn't a category of its own, which would make a routine of it.
      Some(id) if id == usual && solo.category_override_id is None => None
      Some(id) => there(id, "categories")
    },
  }
}

///|
/// A song that was sent, to be kept once the solo is saved.
fn Site::attach_song(
  self : Site,
  solo : Int64,
  form : @web.Fields,
) -> Array[(String, Bytes)] raise {
  guard form.file("song_file") is Some(file) else { return [] }
  guard self.storage is Some(storage) else {
    raise Invalid("Files can't be kept here: RAILS_STORAGE isn't set.")
  }
  let key = (self.new_key)()
  guard stored(storage, key) is Some(path) else {
    raise Invalid("The file can't be kept.")
  }
  let blob : @rows.ActiveStorageBlob = @rows.Row::blank()
  let blob_id = @rows.insert(self.db, {
    ..blob,
    key,
    filename: file.filename,
    content_type: Some(file.content_type),
    byte_size: file.data.length().to_int64(),
    checksum: Some(@base64.encode(@web.md5(file.data))),
    metadata: Some("{\"identified\":true}"),
    // On this machine's disk. showcase moves those to the cloud when it next saves a song.
    service_name: "local",
  })
  // As in Rails, the song that was there before stays in storage.
  self.db.exec(
    "DELETE FROM active_storage_attachments WHERE record_type = 'Solo' AND name = 'song_file' AND record_id = ?",
    [Integer(solo)],
  )
  let attachment : @rows.ActiveStorageAttachment = @rows.Row::blank()
  ignore(
    @rows.insert(self.db, {
      ..attachment,
      name: "song_file",
      record_type: "Solo",
      record_id: solo,
      blob_id,
    }),
  )
  [(path, file.data)]
}

///|
/// Adds someone to a formation. Professionals may only be given credit.
fn Site::add_dancer(
  self : Site,
  solo : Int64,
  dancer : Int64,
  form : @web.Fields,
) -> @rows.Person raise {
  let person : @rows.Person = find(self.db, dancer)
  let blank : @rows.Formation = @rows.Row::blank()
  ignore(
    @rows.insert(self.db, {
      ..blank,
      solo_id: solo,
      person_id: dancer,
      on_floor: !is_professional(person) || form.text("on_floor") != Some("0"),
    }),
  )
  person
}

///|
fn formation_text(formation : Bool) -> String {
  if formation {
    "Formation"
  } else {
    "Solo"
  }
}

///|
/// Where to go once it's saved: nobody has no page, so a studio's own formation goes to the studio.
fn Site::after_solo(
  self : Site,
  person : @rows.Person,
  dancers : Array[Int64],
) -> String raise {
  if person.id == 0 && dancers.get(0) is Some(id) {
    let dancer : @rows.Person = find(self.db, id)
    if dancer.studio_id is Some(studio) {
      return self.studio_path(studio)
    }
  }
  self.person_path(person.id)
}

///|
/// Who's in a formation besides the couple.
fn Site::dancers(self : Site, solo : Int64) -> Array[Int64] raise {
  let rows : Array[@rows.Formation] = @rows.select(
    self.db,
    "WHERE solo_id = ? ORDER BY id",
    [Integer(solo)],
  )
  rows.map(f => f.person_id)
}

///|
fn Site::solo_create(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Answer raise {
  let form = params.expect("solo")
  let event = self.event()
  let judged = self.any_scores()
  let formation = formation_of(form)
  let chosen = self.chosen(form, event, teacher?=formation.get(0), all=true)
  let { person, entry, errors, .. } = chosen
  if !errors.is_empty() && !formation.is_empty() {
    let studio = if person.id == 0 {
      self.db
      .value("SELECT studio_id FROM people WHERE id = ?", [
        Integer(formation[0]),
      ])
      .int()
    } else {
      None
    }
    return self
      .formation_new(
        page,
        Some(person.id.to_string()),
        studio.map(id => id.to_string()),
        errors~,
        typed=form,
      )
      .answer(self, status=422)
  }
  if !errors.is_empty() {
    let routine = form.text("category_override_id") is Some(_)
    return self
      .solo_new(page, Some(person.id.to_string()), routine, errors~, typed=form)
      .answer(self, status=422)
  }
  let dance : @rows.Dance = find(
    self.db,
    form.int("dance_id").unwrap_or(None).unwrap_or(-1),
  )
  let (target, keep) = self.db.transaction(() => {
    self.everyone(entry)
    let entry_id = if entry.id == 0 {
      @rows.insert(self.db, entry)
    } else {
      entry.id
    }
    let heat : @rows.Heat = @rows.Row::blank()
    let heat_id = @rows.insert(self.db, {
      ..heat,
      number: match form.text("number") {
        Some(typed) => cast_number(typed)
        None => Some(0)
      },
      entry_id,
      category: Some("Solo"),
      dance_id: dance.id,
    })
    let last = self.db
      .value("SELECT max(\"order\") FROM solos", [])
      .int()
      .unwrap_or(0)
    let blank : @rows.Solo = @rows.Row::blank()
    let usual = agenda(self.db).usual_category(
      dance.id,
      pro=self.entry_pro(entry_id),
    )
    let solo = self.change_solo(
      { ..blank, heat_id, order: Some(last + 1), },
      form,
      usual,
    )
    let id = @rows.insert(self.db, solo)
    for dancer in formation {
      ignore(self.add_dancer(id, dancer, form))
    }
    (self.after_solo(person, formation), self.attach_song(id, form))
  })
  let answer = self.redirect(
    target,
    notice="\{formation_text(!formation.is_empty())} was successfully created.",
  )
  {
    response: { ..answer.response, keep, },
    broadcasts: self.heats_changed(
      event,
      { total: None, numbered: true, scored: false, },
      judged,
    ),
  }
}

///|
fn Site::solo_update(
  self : Site,
  page : Page,
  id : Int64,
  params : @web.Params,
) -> Answer raise {
  let solo : @rows.Solo = find(self.db, id)
  let heat : @rows.Heat = find(self.db, solo.heat_id)
  let was : @rows.Entry = find(self.db, heat.entry_id)
  let form = params.expect("solo")
  let event = self.event()
  let judged = self.any_scores()
  let formation = formation_of(form)
  let chosen = self.chosen(
    form,
    event,
    age=was.age_id,
    teacher?=formation.get(0),
    all=true,
  )
  let { person, entry, errors, .. } = chosen
  if !errors.is_empty() && !formation.is_empty() {
    return self
      .formation_edit(
        page,
        id,
        Some(person.id.to_string()),
        params.get("heat"),
        params.get("return-to"),
        errors~,
        typed=form,
      )
      .answer(self, status=422)
  }
  if !errors.is_empty() {
    return self
      .solo_edit(
        page,
        id,
        Some(person.id.to_string()),
        params.get("heat"),
        params.get("return-to"),
        errors~,
        typed=form,
      )
      .answer(self, status=422)
  }
  let dance : @rows.Dance = find(
    self.db,
    form.int("dance_id").unwrap_or(Some(heat.dance_id)).unwrap_or(-1),
  )
  let keep = self.db.transaction(() => {
    self.everyone(entry)
    let entry_id = if entry.id == 0 {
      // The same two people are billed as they were.
      let same = entry.lead_id == was.lead_id &&
        entry.follow_id == was.follow_id
      @rows.insert(self.db, {
        ..entry,
        studio_id: if same {
          was.studio_id
        } else {
          None
        },
      })
    } else {
      entry.id
    }
    ignore(
      @rows.update(self.db, heat, {
        ..heat,
        entry_id,
        dance_id: dance.id,
        number: match form.text("number") {
          Some(typed) => cast_number(typed)
          None => heat.number
        },
      }),
    )
    let members : Array[(@rows.Formation, @rows.Person)] = {
      let rows : Array[@rows.Formation] = @rows.select(
        self.db,
        "WHERE solo_id = ? ORDER BY id",
        [Integer(id)],
      )
      rows.map(f => (f, find(self.db, f.person_id)))
    }
    for each in members {
      let (row, dancer) = each
      if !formation.contains(row.person_id) {
        ignore(destroy(self.db, "formations", [row.id]))
      } else if is_professional(dancer) && form.text("on_floor") is Some(floor) {
        ignore(@rows.update(self.db, row, { ..row, on_floor: floor == "1", }))
      }
    }
    let there = members.map(m => m.0.person_id)
    for dancer in formation {
      if !there.contains(dancer) {
        ignore(self.add_dancer(id, dancer, form))
        there.push(dancer)
      }
    }
    let usual = agenda(self.db).usual_category(
      dance.id,
      pro=self.entry_pro(entry_id),
    )
    let changed = self.change_solo(solo, form, usual)
    // Two in the same place: this one goes last.
    let twice = self.db.count(
        "SELECT count(*) FROM solos WHERE \"order\" IS ?",
        [@db.opt_int(solo.order)],
      ) >
      1
    let changed = if twice {
      let last = self.db.value("SELECT max(\"order\") FROM solos", []).int()
      { ..changed, order: Some(last.unwrap_or(0) + 1), }
    } else {
      changed
    }
    ignore(@rows.update(self.db, solo, changed))
    if entry_id != was.id &&
      self.db.count("SELECT count(*) FROM heats WHERE entry_id = ?", [
        Integer(was.id),
      ]) ==
      0 {
      ignore(destroy(self.db, "entries", [was.id]))
    }
    self.attach_song(id, form)
  })
  let answer = self.redirect(
    params
    .get("return-to")
    .bind(own_page)
    .unwrap_or(self.after_solo(person, self.dancers(id))),
    notice="\{formation_text(!formation.is_empty())} was successfully updated.",
  )
  {
    response: { ..answer.response, keep, },
    broadcasts: self.heats_changed(
      event,
      { total: None, numbered: true, scored: false, },
      judged,
    ),
  }
}

///|
/// Removes a solo. One that has a number is scratched instead, and then put back.
fn Site::solo_destroy(
  self : Site,
  id : Int64,
  primary : String?,
) -> Answer raise {
  let person = self.primary(primary.unwrap_or(""))
  let solo : @rows.Solo = find(self.db, id)
  let heat : @rows.Heat = find(self.db, solo.heat_id)
  let event = self.event()
  let judged = self.any_scores()
  let dancers = self.dancers(id)
  let n = number_of_heat(heat)
  let (what, done) = if n != 0 {
    ignore(@rows.update(self.db, heat, { ..heat, number: Some(-n), }))
    (
      if n < 0 {
        "restored"
      } else {
        "scratched"
      },
      ({ total: None, numbered: true, scored: false, } : Changed),
    )
  } else {
    let scored = self.db.transaction(() => {
      let scored = destroy(self.db, "heats", [heat.id])
      let left = self.db.count(
        "SELECT count(*) FROM heats WHERE entry_id = ?",
        [Integer(heat.entry_id)],
      )
      if left == 0 {
        ignore(destroy(self.db, "entries", [heat.entry_id]))
      }
      scored
    })
    ("removed", { total: None, numbered: false, scored, })
  }
  {
    ..self.redirect(
      self.after_solo(person, dancers),
      status=303,
      notice="\{formation_text(!dancers.is_empty())} was successfully \{what}.",
    ),
    broadcasts: self.heats_changed(event, done, judged),
  }
}
