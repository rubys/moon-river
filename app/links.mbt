///|
/// showcase's `up_link`: a link to a page that changes something, which a read-only event shows as
/// a disabled button.
fn Site::up_link(
  self : Site,
  text : String,
  path : String,
  class~ : String,
) -> @web.Html {
  let class = "\{class} disabled:opacity-50 disabled:cursor-not-allowed"
  if self.read_only {
    button_to(
      text,
      path,
      "get",
      class~,
      disabled=true,
      title="database is in read-only mode",
    )
  } else {
    @web.element(
      "a",
      [("class", Some(class)), ("href", Some(path))],
      @web.escaped(text),
    )
  }
}

///|
/// showcase's `up_link` for a button that acts, such as Remove. It says on the form (`confirm`) or on
/// the button (`asks`) what to ask first.
fn Site::up_button(
  self : Site,
  text : String,
  path : String,
  meth : String,
  class~ : String,
  disabled~ : Bool,
  confirm? : String,
  asks? : String,
  params~ : Array[(String, String)] = [],
  turbo~ : Bool = true,
) -> @web.Html {
  let class = "\{class} disabled:opacity-50 disabled:cursor-not-allowed"
  if self.read_only {
    button_to(
      text,
      path,
      meth,
      class~,
      disabled=true,
      title="database is in read-only mode",
      confirm?,
      asks?,
      params~,
      turbo~,
    )
  } else {
    button_to(
      text,
      path,
      meth,
      class~,
      disabled~,
      confirm?,
      asks?,
      params~,
      turbo~,
    )
  }
}

///|
/// Rails' `button_to`: a form that's one button.
fn button_to(
  text : String,
  path : String,
  meth : String,
  class~ : String,
  disabled~ : Bool,
  title? : String,
  confirm? : String,
  asks? : String,
  params~ : Array[(String, String)] = [],
  turbo~ : Bool = true,
) -> @web.Html {
  let out = @web.Out::new()
  out.put(
    @web.tag("form", [
      ("data-turbo-confirm", confirm),
      ("class", Some("button_to")),
      ("method", Some(if meth == "get" { "get" } else { "post" })),
      ("action", Some(path)),
    ]),
  )
  if meth is ("delete" | "patch" | "put") {
    out.put(@web.hidden("_method", meth))
  }
  out.put(
    @web.element(
      "button",
      [
        ("class", Some(class)),
        ("title", title),
        ("data-turbo-confirm", asks),
        ("data-turbo", if turbo { None } else { Some("false") }),
        @web.flag("disabled", disabled),
        ("type", Some("submit")),
      ],
      @web.escaped(text),
    ),
  )
  for p in params {
    out.put(@web.hidden(p.0, p.1))
  }
  out.raw("</form>")
  out.html()
}

///|
/// A setting sent along with a form. One that isn't set is sent empty.
fn hidden_setting(name : String, value : String?) -> @web.Html {
  @web.tag("input", [
    ("type", Some("hidden")),
    ("name", Some(name)),
    ("value", Some(value.unwrap_or(""))),
  ])
}
