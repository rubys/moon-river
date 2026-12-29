///|
/// Every request, on the server and in the browser. `user` is who signed in, if anyone, and
/// `here` whether they're on this machine.
pub fn Site::handle(
  self : Site,
  request : @web.Request,
  access : Access,
) -> Answer {
  let plain = (status, text) => {
    response: @web.Response::text(text, status~),
    broadcasts: [],
  }
  if request.is_forged() {
    return plain(403, "This form came from another site.")
  }
  try self.route(request, access) catch {
    NotFound => plain(404, "Not found")
    Forbidden(ask=true) => { response: @web.ask_to_sign_in(), broadcasts: [], }
    Forbidden(ask=false) =>
      if request.params.get("login") is Some(_) {
        { response: @web.ask_to_sign_in(), broadcasts: [], }
      } else {
        plain(403, "Access to this page is forbidden.")
      }
    Invalid(why) => plain(422, why)
    @web.BadRequest(what) => plain(400, "Bad request: \{what}")
    @db.SqlError(why) => {
      println("\{request.meth} \{request.path}: \{why}")
      plain(500, "Something went wrong")
    }
    e => {
      println("\{request.meth} \{request.path}: \{e}")
      plain(500, "Something went wrong")
    }
  } noraise {
    answer => answer
  }
}

///|
fn id_of(segment : String) -> Int64 raise {
  guard segment != "" &&
    segment.iter().all(c => c is ('0'..<='9')) &&
    segment.length() < 18 else {
    raise NotFound
  }
  @web.cast_int(segment).unwrap_or(0)
}

///|
/// A heat's number in a path: 12 or 12.5.
fn number_of(segment : String) -> Double raise {
  guard segment.split(".").to_array() is ([_] | [_, _]) &&
    segment is ['0'..<='9', ..] &&
    segment.iter().all(c => c is ('0'..<='9' | '.')) else {
    raise NotFound
  }
  let n = @string.parse_double(segment) catch { _ => raise NotFound }
  // Heats that aren't scheduled yet are number 0: there's nothing to judge.
  if n <= 0 {
    raise NotFound
  }
  n
}

///|
/// The routes: a method and the path's parts, after the event's own prefix.
fn Site::route(
  self : Site,
  request : @web.Request,
  access : Access,
) -> Answer raise {
  if self.is_index() {
    return self.index_route(request)
  }
  guard request.path.strip_prefix(self.root) is Some(rest) else {
    raise NotFound
  }
  // The front page is there without its last slash as well.
  guard (if rest == "" { "/" } else { rest.to_owned() }) is ['/', .. path] else {
    raise NotFound
  }
  let parts = path
    .split("/")
    .map(p => @web.unescape(p.to_owned(), plus=false))
    .to_array()
  if parts.length() > 1 && parts[parts.length() - 1] == "" {
    ignore(parts.pop())
  }
  let page : Page = {
    notice: request.notice(),
    font_size: None,
    cable: self.cable_url(request),
    origin: origin(request),
    bare: false,
    main: "container mx-auto mt-28 px-5 flex",
    above: None,
    body: @web.Html::empty(),
  }
  self.allow(self.rule(request.meth, parts), access)
  let get = name => request.params.get(name)
  let form = () => request.params.expect("studio")
  if self.read_only &&
    parts is ["scores", _, "post" | "post-feedback" | "update-rank"] {
    // The page's scripts say so beside the score.
    return {
      response: @web.Response::json("\"database is readonly\"", status=503),
      broadcasts: [],
    }
  }
  if self.read_only && request.meth != "GET" {
    return self.redirect(
      self.root_path(),
      notice="Database is in readonly mode",
    )
  }
  match (request.meth, parts) {
    ("GET", [""]) => self.front(page, access).answer(self)
    ("GET", ["up"]) => { response: @web.Response::text("ok"), broadcasts: [], }
    ("GET", ["public" | "event", "counter"]) =>
      self.counter(page, get("layout"), get("names")).answer(self)
    ("GET", ["public", "counter-art", key]) => self.counter_art(key)
    ("POST", ["event", "start_heat"]) => self.start_heat(get("heat"))
    ("GET", ["scores", "skating", id]) => self.skating_page(page, id_of(id))
    ("POST", ["scores", "skating", id]) => self.skating_again(id_of(id))
    ("GET", ["scores", "callbacks"]) =>
      self.callbacks_page(page, get("details") == Some("true")).answer(self)
    ("GET", ["scores", "details", "callbacks"]) =>
      self.callbacks_page(page, true).answer(self)
    ("POST", ["scores", "callbacks"] | ["scores", "details", "callbacks"]) =>
      self.callbacks_again()
    (
      "GET",
      [
        "scores",
        "by-level"
        | "by-age"
        | "by-studio"
        | "multis"
        | "pros"
        | "instructor" as name,
      ],
    ) =>
      self.scores_page(page, name, get("details") == Some("true")).answer(self)
    ("GET", ["scores", "details", "by-level" | "by-age" | "multis" as name]) =>
      self.scores_page(page, name, true).answer(self)
    (
      "POST",
      [
        "scores",
        "by-level"
        | "by-age"
        | "by-studio"
        | "multis"
        | "pros"
        | "instructor" as name,
      ],
    ) => self.scores_again(name, get("details") == Some("true"))
    ("POST", ["scores", "details", "by-level" | "by-age" | "multis" as name]) =>
      self.scores_again(name, true)
    ("GET", ["scores", judge, "heatlist"]) =>
      self.heatlist(page, id_of(judge), get("style")).answer(self)
    ("GET", ["scores", judge, "heatlist", "qrcode"]) =>
      self.heatlist_qrcode(page, id_of(judge), get("style"))
    ("GET", ["scores", judge, "heat", heat, .. slot]) if slot.length() < 2 => {
      let slot = slot.get(0).map(s => @web.cast_int(s).unwrap_or(0))
      self.heat(
        page,
        id_of(judge),
        number_of(heat),
        slot,
        get("style"),
        get("solos"),
      )
    }
    ("POST", ["scores", judge, "post"]) =>
      self.post_score(id_of(judge), request.params)
    ("POST", ["scores", judge, "post-feedback"]) =>
      self.post_feedback(id_of(judge), request.params)
    ("POST", ["scores", judge, "update-rank"]) =>
      self.update_rank(id_of(judge), request.params)
    ("GET", ["scores", judge, "heats"]) =>
      self.offline_setup(page, id_of(judge)).answer(self)
    // Not under the judge's own address, where their browser would come between: Safari then doesn't
    // ask for a password.
    ("GET", ["offline", judge, "sign-in" | "stop"]) =>
      self.offline_setup(page, id_of(judge)).answer(self)
    ("GET", ["offline", file]) => self.offline_file(file)
    ("GET", ["offline", _, "data"]) => self.offline_data(request)
    ("GET", ["offline", _, "setup"]) =>
      {
        response: @web.Response::json(Json(self.setup()).stringify()),
        broadcasts: [],
      }
    ("POST", ["offline", judge, "changes"]) =>
      self.offline_changes(judge, request)
    ("POST", ["scores", judge, "sort"]) =>
      self.judge_setting(id_of(judge), get("style"), judge => {
        ..judge,
        sort: get("sort"),
      })
    ("POST", ["people" | "scores", judge, "show_assignments"]) => {
      guard get("show") is Some(show) else {
        raise @web.BadRequest("show is missing")
      }
      self.judge_setting(id_of(judge), get("style"), judge => {
        ..judge,
        show_assignments: show,
      })
    }
    ("GET", ["entries"]) =>
      self.entries_index(page, request.params, dance=get("dance")).answer(self)
    ("GET", ["dances", id, "entries"]) =>
      self.entries_index(page, request.params, dance=Some(id)).answer(self)
    ("POST", ["entries", "split_multi"]) => self.split_multi(request.params)
    ("POST", ["entries", "reset_splits"]) => self.reset_splits(get("dance"))
    ("POST", ["entries", "reset_ages"]) => self.reset_ages()
    ("GET", ["multis", "new"]) => self.multi_new(page).answer(self)
    ("POST", ["multis"]) =>
      self.multi_create(page, request.params.expect("dance"))
    ("GET", ["multis", id, "edit"]) =>
      self.multi_edit(page, id_of(id)).answer(self)
    ("PATCH" | "PUT", ["multis", id]) =>
      self.multi_update(page, id_of(id), request.params.expect("dance"))
    ("DELETE", ["multis", id]) => self.multi_destroy(id_of(id))
    ("GET", ["entries", "couples"]) =>
      self.entries_of_couples(page).answer(self)
    ("GET", ["entries", "new"]) =>
      self.entry_new(page, get("primary")).answer(self)
    ("POST", ["entries"]) => self.entry_create(page, request.params)
    ("GET", ["entries", id]) => self.entry_show(page, id_of(id)).answer(self)
    ("GET", ["entries", id, "edit"]) =>
      self.entry_edit(page, id_of(id), get("primary"), get("next")).answer(self)
    ("PATCH" | "PUT", ["entries", id]) =>
      self.entry_update(page, id_of(id), request.params)
    ("DELETE", ["entries", id]) => self.entry_destroy(id_of(id), get("primary"))
    ("GET", ["solos"]) => self.solos_page(page).answer(self)
    ("POST", ["solos"]) => self.solo_create(page, request.params)
    ("POST", ["solos", "drop"]) => self.solo_drop(request)
    ("POST", ["solos", "sort_level"]) => self.solos_by_level()
    ("POST", ["solos", "sort_gap"]) => self.solos_by_gap()
    ("GET", ["solos", "new"]) =>
      self.solo_new(page, get("primary"), !blank(get("routine"))).answer(self)
    ("GET", ["formations", "new"]) =>
      self.formation_new(page, get("primary"), get("studio")).answer(self)
    ("GET", ["formations", id, "edit"]) =>
      self
      .formation_edit(
        page,
        id_of(id),
        get("primary"),
        get("heat"),
        get("return_to"),
      )
      .answer(self)
    ("GET", ["solos", "djlist"]) => self.djlist(page).answer(self)
    ("GET", ["solos", "djlist.zip"]) => self.djlist_zip()
    ("GET", ["solos", id]) => self.solo_show(page, id_of(id)).answer(self)
    ("GET", ["solos", id, "song"]) => self.solo_song(id_of(id))
    ("GET", ["solos", id, "song", key]) => self.solo_song(id_of(id), key~)
    ("GET", ["recordings", judge, "heat", heat, .. slot]) if slot.length() < 2 =>
      self.recording_heat(
        page,
        id_of(judge),
        number_of(heat),
        if slot is [slot] {
          Some(id_of(slot))
        } else {
          None
        },
      )
    ("POST", ["recordings", judge, "heat", heat, "upload"]) =>
      self.upload_recording(id_of(judge), id_of(heat), request)
    ("GET", ["recordings", id, "audio"]) =>
      self.recording_audio(id_of(id), get("key"))
    ("DELETE", ["recordings", id]) => self.recording_destroy(id_of(id), request)
    ("GET", ["public", "recordings", "student", token]) =>
      self.student_recordings(page, token)
    ("GET", ["public", "recordings", "student", token, id]) =>
      self.student_audio(token, id_of(id), get("key"))
    ("GET", ["dances", id, "songs"]) =>
      self.dance_songs(page, id_of(id)).answer(self)
    ("POST", ["dances", id, "upload-songs"]) =>
      self.upload_songs(id_of(id), request.params.files("song[files][]"))
    ("POST", ["songs", "drop"]) => self.song_drop(request)
    ("GET", ["songs", id, "file"]) =>
      match self.file_of("Song", id_of(id)) {
        Some(blob) => self.play(blob)
        None => raise NotFound
      }
    ("GET", ["songs", id, "edit"]) =>
      self.song_edit(page, id_of(id)).answer(self)
    ("PATCH" | "PUT", ["songs", id]) =>
      self.song_update(page, id_of(id), request.params.expect("song"))
    ("DELETE", ["songs", id]) => self.song_destroy(id_of(id))
    ("GET", ["solos", id, "edit"]) =>
      self
      .solo_edit(page, id_of(id), get("primary"), get("heat"), get("return_to"))
      .answer(self)
    ("PATCH" | "PUT", ["solos", id]) =>
      self.solo_update(page, id_of(id), request.params)
    ("DELETE", ["solos", id]) => self.solo_destroy(id_of(id), get("primary"))
    ("GET", ["dances"]) => self.dances_index(page).answer(self)
    ("GET", ["dances", "new"]) => self.dance_new(page).answer(self)
    ("POST", ["dances"]) =>
      self.dance_create(page, request.params.expect("dance"))
    ("POST", ["dances", "drop"]) => self.dance_drop(page, request)
    ("GET", ["dances", "form"]) => self.dances_form(page).answer(self)
    ("POST", ["dances", "form-update"]) => self.arrange_dances(request.params)
    ("GET", ["dances", "trophies"]) => self.trophies(page).answer(self)
    ("GET", ["dances", id, "edit"]) => self.dance_edit(page, id_of(id))
    ("GET", ["dances", id, "heats"]) =>
      self.dance_heats(page, id_of(id)).answer(self)
    ("PATCH" | "PUT", ["dances", id]) =>
      self.dance_update(page, id_of(id), request.params.expect("dance"))
    ("DELETE", ["dances", id]) => self.dance_destroy(id_of(id))
    ("GET", ["heats"]) =>
      self.heats_index(page, get("cat"), get("heat")).answer(self)
    ("GET", ["heats", "limits"]) => self.limits(page).answer(self)
    ("POST", ["heats", "redo"]) =>
      self.unless_locked(self.heats_path(), () => self.redo())
    ("POST", ["heats", "undo"]) =>
      self.unless_locked(self.heats_path(), () => self.heats_undo())
    ("POST", ["heats", "clean"]) =>
      self.unless_locked(self.heats_path(), () => self.heats_clean())
    ("POST", ["heats", "renumber"]) => self.heats_renumber(request)
    ("POST", ["heats", "drop"]) => self.heat_drop(request)
    ("POST", ["heats", "schedule"]) => self.schedule_late()
    ("GET", ["heats", id, "edit"]) =>
      self
      .heat_edit(page, id_of(id), get("primary"), get("return_to"))
      .answer(self)
    ("PATCH" | "PUT", ["heats", id]) =>
      self.heat_update(page, id_of(id), request.params)
    ("DELETE", ["heats", id]) =>
      self.heat_destroy(id_of(id), get("return-to"), get("primary"))
    ("GET", ["categories"]) =>
      self.categories_index(page, settings=!blank(get("settings"))).answer(self)
    ("GET", ["categories", "new"]) => self.category_new(page).answer(self)
    ("POST", ["categories"]) => self.category_create(page, request.params)
    ("POST", ["categories", "redo"]) =>
      self.unless_locked(self.categories_path(), () => self.redo_agenda())
    ("POST", ["categories", "drop"]) => self.category_drop(page, request)
    ("POST", ["categories", "toggle_lock"]) =>
      self.lock_agenda(get("return_to"))
    ("GET", ["categories", id, "edit"]) =>
      self
      .category_edit(page, id_of(id), part=get("part") is Some(_))
      .answer(self)
    ("PATCH" | "PUT", ["categories", id]) =>
      self.category_update(
        page,
        id_of(id),
        request.params,
        part=get("part") is Some(_),
      )
    ("DELETE", ["categories", id]) =>
      self.category_destroy(id_of(id), part=get("part") is Some(_))
    ("POST", ["categories", id, "toggle_lock"]) => self.lock_category(id_of(id))
    ("POST", ["dances", "agenda"]) => self.dance_agenda(request.params)
    ("GET", ["studios", id, "solos"]) =>
      self.studio_solos(page, id_of(id)).answer(self)
    ("GET", ["people"]) => self.people_index(page, request.params).answer(self)
    ("GET", ["people", "students"]) =>
      self.people_of(page, "Student", get("sort")).answer(self)
    ("GET", ["people", "guests"]) =>
      self.people_of(page, "Guest", get("sort")).answer(self)
    ("GET", ["people", "professionals"]) =>
      self.professionals(page, get("sort")).answer(self)
    ("GET", ["people", "staff"]) => self.staff(page, get("sort")).answer(self)
    ("GET", ["people", "couples"]) => self.couples_page(page).answer(self)
    ("GET", ["people", "package", id]) =>
      self.people_with(page, id_of(id), get("sort")).answer(self)
    ("GET", ["people", "certificates"]) =>
      self.certificates_form(page, None).answer(self)
    ("POST", ["people", "certificates" | "certificates.typst"]) =>
      self.certificates(page, request.params)
    ("POST", ["people", "studio_list"]) =>
      self.student_list(request.params.get("studio_id"))
    ("GET", ["people", "backs"]) => self.backs_page(page).answer(self)
    ("GET", ["people", "back-numbers.typst"]) =>
      self.back_numbers(get("papersize"))
    ("GET", ["people", "labels.typst"]) => self.labels(get("papersize"))
    ("GET", ["people", "heats.typst"]) => self.all_heat_sheets(get("papersize"))
    ("GET", ["people", id, "heats.typst"]) =>
      self.person_heat_sheet(get("papersize"), id_of(id))
    ("GET", ["studios", id, "heats.typst"]) =>
      self.studio_heat_sheets(get("papersize"), id_of(id))
    ("GET", ["people", "scores.typst"]) =>
      self.all_score_sheets(get("papersize"))
    ("GET", ["people", id, "scores.typst"]) =>
      self.person_score_sheet(get("papersize"), id_of(id))
    ("GET", ["studios", id, "scores.typst"]) =>
      self.studio_score_sheets(get("papersize"), id_of(id))
    ("GET", ["event.json"]) => self.export_event()
    ("GET", ["judge.json"]) => self.export_judges()
    ("GET", ["event.sqlite3"]) => self.export_database()
    ("GET", ["studios", "labels.csv"]) => self.export_labels()
    ("GET", ["scores", "comments.csv"]) => self.export_comments()
    ("GET", ["people", "guest-passes.typst"]) =>
      self.guest_passes(get("papersize"))
    ("GET", ["people", "staff.typst"]) =>
      self.print_staff(get("papersize"), get("sort"))
    ("GET", ["heats", "djlist.typst"]) =>
      self.print_dance_list(get("papersize"))
    ("GET", ["answers", "report.typst"]) => self.print_answers(get("papersize"))
    ("GET", ["tables", "list.typst"]) => self.print_tables(get("papersize"))
    ("GET", ["tables", "by_studio.typst"]) =>
      self.print_tables_by_studio(get("papersize"))
    ("GET", ["studios", "invoices.typst"]) =>
      self.all_invoices(get("papersize"))
    ("GET", ["studios", id, "invoice.typst"]) =>
      self.studio_invoice(get("papersize"), id_of(id), students=false)
    ("GET", ["studios", id, "student-invoices.typst"]) =>
      self.studio_invoice(get("papersize"), id_of(id), students=true)
    ("GET", ["people", id, "invoice.typst"]) =>
      self.person_invoice(get("papersize"), id_of(id), dancing=true)
    ("GET", ["people", id, "instructor_invoice.typst"]) =>
      self.person_invoice(get("papersize"), id_of(id), dancing=false)
    ("GET", ["heats", "book.typst"]) =>
      self.heat_book(get("papersize"), get("type"), get("judge"), get("solos"))
    (
      "GET",
      [
        "people",
        "back-numbers"
        | "labels"
        | "heats"
        | "scores"
        | "guest-passes",
      ]
      | ["people", _, "heats" | "scores" | "invoice" | "instructor_invoice"]
      | ["studios", "invoices"]
      | ["studios", _, "heats" | "scores" | "invoice" | "student-invoices"]
      | ["heats", "book" | "djlist"]
      | ["answers", "report"],
    ) => self.to_pdf(parts, request.params)
    ("GET", ["answers"]) => self.answers(page).answer(self)
    ("GET", ["event", "publish"]) => self.publish(page).answer(self)
    ("GET", ["event", "qrcode"]) => self.qrcode(page).answer(self)
    ("POST", ["people", "backs"]) => self.assign_backs(request.params)
    ("POST", ["people", "type"]) =>
      self.person_parts(request.params, type_only=true)
    ("POST", ["people", "package"]) =>
      self.person_parts(request.params, type_only=false)
    ("GET", ["people", "get_questions"]) =>
      self.person_questions(request.params)
    ("GET", ["people", "new"]) =>
      self.person_new(page, get("studio"), get("source")).answer(self)
    ("POST", ["people"]) => self.person_create(page, request.params)
    ("GET", ["people", id, "edit"]) =>
      self.person_edit(page, id_of(id), get("return_to")).answer(self)
    ("PATCH" | "PUT", ["people", id]) =>
      self.person_update(page, id_of(id), request)
    ("GET", ["people", id]) => self.person_show(page, id_of(id)).answer(self)
    ("DELETE", ["people", id]) => self.person_destroy(id_of(id))
    ("POST", ["people", id, "remove_option"]) =>
      self.remove_option(id_of(id), get("option"))
    ("GET", ["people", id, "payments"]) =>
      self.payments_page(page, id_of(id)).answer(self)
    ("POST", ["people", id, "payments"]) =>
      self.payment_save(page, id_of(id), None, request.params.expect("payment"))
    ("GET", ["people", id, "payments", "new"]) =>
      self.payment_new(page, id_of(id)).answer(self)
    ("GET", ["people", id, "payments", payment, "edit"]) =>
      self.payment_edit(page, id_of(id), id_of(payment)).answer(self)
    ("PATCH" | "PUT", ["people", id, "payments", payment]) => {
      let person = id_of(id)
      let was = self.payment(person, id_of(payment))
      self.payment_save(
        page,
        person,
        Some(was),
        request.params.expect("payment"),
      )
    }
    ("DELETE", ["people", id, "payments", payment]) =>
      self.payment_destroy(id_of(id), id_of(payment))
    ("POST", ["people", id, "toggle_present"]) =>
      self.judge_answer(
        id_of(id),
        judge => { ..judge, present: !judge.present, },
        judge => ("present", Json::boolean(judge.present)),
      )
    ("POST", ["people", id, "ballroom"]) => {
      let ballroom = get("ballroom").unwrap_or("Both")
      self.judge_answer(id_of(id), judge => { ..judge, ballroom, }, judge => {
        ("ballroom", Json::string(judge.ballroom))
      })
    }
    ("POST", ["people", id, "assign_judges"]) => self.assign_judges(id_of(id))
    ("POST", ["people", id, "reset_assignments"]) =>
      self.reset_assignments(id_of(id))
    ("POST", ["people", id, "review_solos"]) => {
      let review_solos = get("review_solos").unwrap_or("Both")
      self.judge_answer(id_of(id), judge => { ..judge, review_solos, }, judge => {
        ("review_solos", Json::string(judge.review_solos))
      })
    }
    ("GET", ["event", "summary"]) => self.summary(page).answer(self)
    ("GET", ["event", "settings"]) =>
      match get("tab") {
        Some(tab) if tab != "Clone" =>
          self.settings_page(page, tab, self.event(), []).answer(self)
        _ => self.first_settings(page, access).answer(self)
      }
    ("GET", ["event", "clone"]) => self.clone_page(page, access).answer(self)
    ("POST", ["event", "clone"]) =>
      self.clone_event(page, access, request.params)
    ("GET", ["event", "ages" | "levels" | "dances" as list]) =>
      self.list_page(page, list).answer(self)
    ("POST", ["event", "ages" | "levels" | "dances" as list]) =>
      self.save_list(page, list, get(list).unwrap_or(""))
    ("POST", ["heats", "reset_open"]) => self.reset_heats("Closed", "Open")
    ("POST", ["heats", "reset_closed"]) => self.reset_heats("Open", "Closed")
    ("POST", ["scores", "reset"]) => self.reset_scores()
    ("PATCH" | "PUT", ["event", _]) => self.save_event(page, request.params)
    ("GET", ["feedbacks"]) => self.feedbacks_page(page).answer(self)
    ("POST", ["feedbacks", "update_values"]) =>
      self.save_feedback_names(request.params)
    ("POST", ["feedbacks", "update_abbrs"]) =>
      self.save_feedback_abbrs(request.params)
    ("POST", ["feedbacks", "drop"]) => self.feedback_drop(request)
    ("POST", ["feedbacks", "reset"]) => self.reset_feedbacks()
    ("GET", ["billables"]) => self.billables_index(page).answer(self)
    ("POST", ["billables"]) =>
      self.billable_save(page, None, request.params.expect("billable"))
    ("GET", ["billables", "new"]) =>
      self.billable_new(page, get("type")).answer(self)
    ("POST", ["billables", "drop"]) => self.billable_drop(request)
    ("POST", ["billables", "add-age-costs"]) => self.add_discount()
    ("POST", ["billables", "update-age-costs"]) =>
      self.save_discounts(request.params)
    ("GET", ["billables", id, "edit"]) =>
      self.billable_edit(page, id_of(id)).answer(self)
    ("PATCH" | "PUT", ["billables", id]) =>
      self.billable_save(
        page,
        Some(find(self.db, id_of(id))),
        request.params.expect("billable"),
        from?=request.header("referer"),
      )
    ("DELETE", ["billables", id]) => self.billable_destroy(id_of(id))
    ("GET", ["billables", id, "people"]) =>
      self.package_people(page, id_of(id)).answer(self)
    ("POST", ["billables", id, "people"]) =>
      self.give_package(id_of(id), request.params)
    ("GET", ["billables", id, "missing"]) =>
      self.missing_people(page, id_of(id)).answer(self)
    ("GET", ["public", "heats"]) =>
      self
      .public_heats(
        page,
        match get("q") {
          Some(q) => Some(q)
          None => get("search")
        },
      )
      .answer(self)
    ("GET", ["public", "tables"]) =>
      self
      .public_tables(page, get("option_id"), get("q"), get("search"))
      .answer(self)
    ("GET", ["tables"]) =>
      self.tables_index(page, get("option_id")).answer(self)
    ("POST", ["tables"]) => self.table_create(page, request.params)
    ("GET", ["tables", "new"]) =>
      self.table_new(page, get("option_id")).answer(self)
    ("GET", ["tables", "arrange"]) =>
      self.arrange_tables(page, get("option_id")).answer(self)
    ("POST", ["tables", "update-positions"]) =>
      self.place_tables(request.params)
    ("POST", ["tables", "assign"]) =>
      self.seat_all(get("option_id"), pack=false)
    ("POST", ["tables", "pack"]) => self.seat_all(get("option_id"), pack=true)
    ("PATCH", ["tables", "renumber"]) => self.renumber_tables(get("option_id"))
    ("DELETE", ["tables", "reset"]) => self.reset_tables(get("option_id"))
    ("POST", ["tables", "move-person"]) => self.move_person(request)
    ("GET", ["tables", "studio", id]) =>
      self.studio_tables(page, id_of(id), get("option_id")).answer(self)
    ("GET", ["tables", "list"]) => self.tables_list(page).answer(self)
    ("GET", ["tables", "by_studio"]) => self.tables_by_studio(page).answer(self)
    ("GET", ["tables", "qrcode"]) =>
      self.tables_qrcode(page, get("option_id")).answer(self)
    ("GET", ["tables", id]) => self.table_show(page, id_of(id)).answer(self)
    ("GET", ["tables", id, "edit"]) =>
      self.table_edit(page, id_of(id)).answer(self)
    ("PATCH" | "PUT", ["tables", id]) =>
      self.table_update(page, id_of(id), request.params)
    ("DELETE", ["tables", id]) => self.table_destroy(id_of(id))
    ("GET", ["studios"]) => self.studios_index(page).answer(self)
    ("GET", ["studios", "new"]) => self.studio_new(page).answer(self)
    ("POST", ["studios"]) => self.studio_create(page, form())
    ("GET", ["studios", id]) => {
      let id = id_of(id)
      self.studio_show(page, id).answer(self)
    }
    ("GET", ["studios", id, "edit"]) =>
      self.studio_edit(page, id_of(id)).answer(self)
    ("PATCH" | "PUT", ["studios", id]) =>
      self.studio_update(page, id_of(id), form())
    ("POST", ["studios", id, "unpair"]) =>
      self.studio_unpair(id_of(id), request.params.get("pair"))
    ("DELETE", ["studios", id]) => self.studio_destroy(id_of(id))
    _ => raise NotFound
  }
}
