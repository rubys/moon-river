///|
/// A page on its way to being sent.
priv struct Page {
  notice : String?
  font_size : String?
  /// Where the page connects for live updates.
  cable : String
  /// The scheme and host the browser asked: https://smooth.fly.dev
  origin : String
  /// Without the logo, to leave more room.
  bare : Bool
  /// How the page is laid out: its `<main>`'s classes.
  main : String
  /// What comes above that, such as tabs.
  above : @web.Html?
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
  notice? : String,
  status~ : Int32 = 302,
) -> Answer {
  let response = @web.Response::redirect(to, status~)
  {
    response: match notice {
      Some(text) => response.with_notice(text, root=self.root)
      None => response
    },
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
/// Where the browser asked, through Navigator or not: `https://` and the host.
fn origin(request : @web.Request) -> String {
  let last = name => {
    request
    .header(name)
    .map(v => @web.strip(v.split(",").last().unwrap_or("").to_owned()))
  }
  let scheme = last("x-forwarded-proto").unwrap_or("http")
  let host = last("x-forwarded-host").unwrap_or(
    request.header("host").unwrap_or(""),
  )
  "\{scheme}://\{host}"
}

///|
/// The WebSocket for live updates, which Navigator answers. The page's scripts want a whole URL.
fn Site::cable_url(self : Site, request : @web.Request) -> String {
  // http and https become ws and wss.
  let at = origin(request).strip_prefix("http").unwrap_or("").to_owned()
  "ws\{at}\{self.cable.unwrap_or("\{self.root}/cable")}"
}
