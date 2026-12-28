// The Publish page: everything that's printed or exported, and how the public pages look.

///|
/// Fonts for the public pages: what's shown, and the style's `font-family`.
let fonts : Array[(String, String)] = [
  ("Algerian Regular", "Algerian"),
  ("Helvetica, Arial", "Arial"),
  ("Berlin Sans FB Demi Bold", "Berlin Sans FB"),
  ("Bevan Regular", "Bevan"),
  ("Courier New, Courier", "Courier New"),
  ("Georgia", "Georgia"),
  ("Times New Roman, Times", "Times New Roman"),
  ("Trebuchet MS", "Trebuchet MS"),
  ("Verdana", "Verdana"),
]

///|
/// What there is to print or export.
priv struct Published {
  tables : Bool
  questions : Bool
  scores : Bool
}

///|
/// The links to what's printed: a name, and where, or None if this event doesn't have it.
fn Site::printed(
  self : Site,
  event : @rows.Event,
  has : Published,
) -> Array[(String, String?)] {
  let pdf = path => Some(self.pdf_path(path, typst=true))
  let tagged = path => Some(self.pdf_path(path, typst=true, tagged=true))
  let book = kind => {
    Some(self.pdf_path("/heats/book", query=[("type", Some(kind))], typst=true))
  }
  let list = [
    ("Invoices", tagged("/studios/invoices")),
    ("Master Heat Book", pdf("/heats/book")),
    ("Judge Heat Book", book("judge")),
    ("Emcee Heat Book", book("emcee")),
    ("DJ Dance list", pdf("/heats/djlist")),
    ("Individual Heat Sheets", pdf("/people/heats")),
    (
      "Back Numbers",
      if event.backnums {
        pdf("/people/back-numbers")
      } else {
        None
      },
    ),
    ("Labels", pdf("/people/labels")),
    ("Guest Passes", pdf("/people/guest-passes")),
  ]
  if has.tables {
    list.push(("Table List", pdf("/tables/list")))
    list.push(("Tables by Studio", pdf("/tables/by_studio")))
  }
  list.push(("Student Scores", tagged("/people/scores")))
  list.push(("Staff", pdf("/people/staff")))
  if has.questions {
    list.push(("Question Answers", tagged("/answers/report")))
  }
  list
}

///|
/// Where the public pages are, and a QR code for the heats there.
fn Site::public_code(
  self : Site,
  page : Page,
) -> (String, @web.Html) raise {
  let at = "\{page.origin}\{self.root}/public"
  guard @qr.encode("\{at}/heats") is Some(code) else {
    raise @web.BadRequest("too long for a QR code")
  }
  (at, @web.Html::raw(code.svg()))
}

///|
fn Site::publish(self : Site, page : Page) -> Page raise {
  let (at, code) = self.public_code(page)
  let any = table => self.db.count("SELECT count(*) FROM \{table}", []) > 0
  let has : Published = {
    tables: any("tables"),
    questions: any("questions"),
    scores: any("scores"),
  }
  let form : @web.Form = { model: "event", errors: [] }
  page.showing(publish_page(self, self.event(), form, at, code, has))
}

///|
fn Site::qrcode(self : Site, page : Page) -> Page raise {
  let (at, code) = self.public_code(page)
  let event = self.event()
  page.showing(
    event_qrcode(
      event,
      event.date.map(day => self.long_date(day)).unwrap_or(""),
      at,
      code,
    ),
  )
}

///|
/// How the public pages look, which the Publish page saves as soon as it's changed.
fn Site::save_public_pages(self : Site, form : @web.Fields) -> Answer raise {
  let was = self.event()
  let flag = (name, was) => {
    form.text(name).map(v => v == "1").unwrap_or(was)
  }
  ignore(
    @rows.update(
      self.db,
      was,
      put_right({
        ..was,
        font_family: form.text("font_family").unwrap_or(was.font_family),
        font_size: form.text("font_size").unwrap_or(was.font_size),
        include_times: flag("include_times", was.include_times),
        print_studio_heats: flag("print_studio_heats", was.print_studio_heats),
      }),
    ),
  )
  self.redirect(
    "\{self.root}/event/settings",
    notice="Event was successfully updated.",
  )
}

///|
/// What was once only a web page for Chrome to print is only printed here: the page's address goes to the PDF.
fn Site::to_pdf(
  self : Site,
  parts : Array[String],
  params : @web.Params,
) -> Answer {
  let query = ["judge", "solos", "sort", "type"].map(name => {
    (name, params.get(name))
  })
  if self.papersize is None {
    query.push(("papersize", params.get("papersize")))
  }
  // Tagged as the links to them are: what's likely to be read on a screen.
  let tagged = parts.length() == 3 ||
    parts is [_, "invoices" | "scores" | "report"]
  self.redirect(
    self.pdf_path("/\{parts.join("/")}", query~, tagged~, typst=true),
  )
}
