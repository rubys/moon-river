///|
/// A page on its way to being sent.
priv struct Page {
  notice : String?
  font_size : String?
  body : @web.Html
}

///|
fn Page::showing(self : Page, body : @web.Html) -> Page {
  { ..self, body, }
}

///|
/// The page in showcase's layout.
fn Page::answer(self : Page, site : Site, status? : Int = 200) -> Answer {
  let response = @web.Response::html(layout(site, self), status~)
  let response = match self.notice {
    Some(_) => response.without_notice(root=site.root)
    None => response
  }
  { response, broadcasts: [] }
}

///|
fn Site::redirect(self : Site, to : String, notice~ : String, status? : Int = 302) -> Answer {
  {
    response: @web.Response::redirect(to, status~).with_notice(notice, root=self.root),
    broadcasts: [],
  }
}

///|
/// The layout's `<body>` attributes.
fn Site::body_attributes(self : Site) -> Array[(String, String?)] {
  let watch = "turbo-streams post-console-log"
  let start : Array[(String, String?)] = match self.region {
    Some(Region(r)) => [("data-region", Some(r)), ("data-controller", Some("\{watch} region"))]
    Some(Machine(m)) => [("data-machine", Some(m)), ("data-controller", Some("\{watch} region"))]
    None => [("data-controller", Some(watch))]
  }
  [
    ..start,
    ("data-turbo-prefetch", Some("false")),
    ("data-locale", Some(self.locale.replace_all(old="_", new="-"))),
  ]
}
