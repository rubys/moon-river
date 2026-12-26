///|
/// Markup that's safe to send as it is. Text becomes Html only by being escaped, by a template, or
/// by `raw`, so what a user typed can't reach a page unescaped by accident.
struct Html {
  markup : String
}

///|
/// Trusts `markup`. Never give it anything a user typed.
pub fn Html::raw(markup : String) -> Html {
  { markup, }
}

///|
pub fn Html::empty() -> Html {
  { markup: "", }
}

///|
pub fn Html::text(self : Html) -> String {
  self.markup
}

///|
/// What a template's `<%= %>` accepts.
pub(open) trait Render {
  fn render(Self) -> Html
}

///|
pub fn escape(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\'' => out.write_string("&#39;")
      _ => out.write_char(c)
    }
  }
  out.to_string()
}

///|
pub fn escaped(s : String) -> Html {
  { markup: escape(s), }
}

///|
pub impl Render for Html with fn render(self) {
  self
}

///|
pub impl Render for String with fn render(self) {
  { markup: escape(self), }
}

///|
pub impl Render for Int32 with fn render(self) {
  { markup: self.to_string(), }
}

///|
pub impl Render for Int64 with fn render(self) {
  { markup: self.to_string(), }
}

///|
pub impl[T : Render] Render for T? with fn render(self) {
  match self {
    Some(x) => x.render()
    None => Html::empty()
  }
}

///|
/// Where a template writes.
struct Out {
  buf : StringBuilder
}

///|
pub fn Out::new() -> Out {
  { buf: StringBuilder(), }
}

///|
pub fn Out::raw(self : Out, markup : String) -> Unit {
  self.buf.write_string(markup)
}

///|
pub fn[T : Render] Out::put(self : Out, x : T) -> Unit {
  self.buf.write_string(x.render().markup)
}

///|
pub fn Out::html(self : Out) -> Html {
  { markup: self.buf.to_string(), }
}

///|
/// A start tag. An attribute that's None is left out; Some("") is written with an empty value.
pub fn tag(name : String, attrs : Array[(String, String?)]) -> Html {
  let out = StringBuilder()
  out.write_string("<\{name}")
  for a in attrs {
    if a.1 is Some(v) {
      out.write_string(" \{a.0}=\"\{escape(v)}\"")
    }
  }
  out.write_string(">")
  { markup: out.to_string(), }
}

///|
pub fn element(
  name : String,
  attrs : Array[(String, String?)],
  content : Html,
) -> Html {
  { markup: "\{tag(name, attrs).markup}\{content.markup}</\{name}>", }
}

///|
/// A boolean attribute, as Rails writes one.
pub fn flag(name : String, on : Bool) -> (String, String?) {
  (name, if on { Some(name) } else { None })
}
