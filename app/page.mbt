///|
/// A page on its way to being sent.
priv struct Page {
  notice : String?
  font_size : String?
  /// Where the page connects for live updates.
  cable : String
  body : @web.Html
}

///|
fn Page::showing(self : Page, body : @web.Html) -> Page {
  { ..self, body, }
}

///|
/// The page in showcase's layout.
fn Page::answer(self : Page, site : Site, status~ : Int32 = 200) -> Answer {
  let response = @web.Response::html(layout(site, self), status~)
  let response = match self.notice {
    Some(_) => response.without_notice(root=site.root)
    None => response
  }
  { response, broadcasts: [], }
}

///|
fn Site::redirect(
  self : Site,
  to : String,
  notice~ : String,
  status~ : Int32 = 302,
) -> Answer {
  {
    response: @web.Response::redirect(to, status~).with_notice(
      notice,
      root=self.root,
    ),
    broadcasts: [],
  }
}

///|
/// The layout's `<body>` attributes.
fn Site::body_attributes(self : Site) -> Array[(String, String?)] {
  let watch = "turbo-streams post-console-log"
  let start : Array[(String, String?)] = match self.region {
    Some(Region(r)) =>
      [("data-region", Some(r)), ("data-controller", Some("\{watch} region"))]
    Some(Machine(m)) =>
      [("data-machine", Some(m)), ("data-controller", Some("\{watch} region"))]
    None => [("data-controller", Some(watch))]
  }
  [
    ..start,
    ("data-turbo-prefetch", Some("false")),
    ("data-locale", Some(self.locale.replace_all(old="_", new="-"))),
  ]
}

///|
/// The WebSocket for live updates, which Navigator answers. The page's scripts want a whole URL.
fn Site::cable_url(self : Site, request : @web.Request) -> String {
  let last = name => {
    request
    .header(name)
    .map(v => @web.strip(v.split(",").last().unwrap_or("").to_owned()))
  }
  let scheme = if last("x-forwarded-proto") == Some("https") {
    "wss"
  } else {
    "ws"
  }
  let host = last("x-forwarded-host").unwrap_or(
    request.header("host").unwrap_or(""),
  )
  "\{scheme}://\{host}\{self.cable.unwrap_or("\{self.root}/cable")}"
}
