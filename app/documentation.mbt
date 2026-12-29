// Showcase's documentation. bin/assets has Rails make its pages, and what's around them is put on here. They're for
// anyone, and the same for every event.

///|
/// A page of it, by its name: "tasks/Counter", or "" for the first.
fn Site::docs_path(self : Site, page : String) -> String {
  "\{self.assets}/docs/\{page}"
}

///|
/// The page that's asked for: its file is called that. None if the path isn't of one. Its own links may have .md at
/// the end, as the files they're made from do.
pub fn Site::docs_page(self : Site, path : String) -> String? {
  guard path.strip_prefix(self.docs_path("")) is Some(name) else { None }
  let name = name.strip_suffix(".md").unwrap_or(name).to_owned()
  if name == "" {
    return Some("index")
  }
  let plain = name
    .split("/")
    .all(part => {
      !part.is_empty() &&
      part
      .iter()
      .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_'))
    })
  if plain {
    Some(name)
  } else {
    None
  }
}

///|
/// Whether it's asked for without the slash that its first page's links go by.
pub fn Site::docs_bare(self : Site, path : String) -> Bool {
  "\{path}/" == self.docs_path("")
}

///|
/// To where it starts.
pub fn Site::docs_start(self : Site) -> @web.Response {
  @web.Response::redirect(self.docs_path(""), status=302)
}

///|
/// `head` and `text` are what Rails made.
pub fn Site::docs_answer(
  self : Site,
  name : String,
  head : String,
  text : String,
) -> @web.Response {
  @web.Response::html(
    docs_layout(self, name, @web.Html::raw(head), @web.Html::raw(text)),
    status=200,
  )
}
