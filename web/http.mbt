///|
/// A request, however it came: over HTTP on the server, or from a page in the browser.
pub struct Request {
  meth : String
  /// Without the query, still encoded.
  path : String
  params : Params
  /// Names in lower case.
  headers : Map[String, String]
  body : Bytes
}

///|
/// Reads the query and any form or JSON in `body`. A form's `_method` replaces POST, as in Rails.
pub fn Request::new(
  meth : String,
  target : String,
  headers : Map[String, String],
  body : Bytes,
) -> Request raise BadRequest {
  let (path, query) = cut(target, "?")
  let params = Params::empty()
  params.fields.append(parse_query(query.unwrap_or("")))
  let kind = headers.get("content-type").unwrap_or("")
  if kind.has_prefix("application/x-www-form-urlencoded") {
    params.fields.append(parse_query(@utf8.decode_lossy(body)))
  } else if kind.has_prefix("application/json") {
    params.fields.append(parse_json(body))
  } else if kind.has_prefix("multipart/form-data") {
    let form = parse_multipart(kind, body)
    params.fields.append(form.fields)
    params.files.append(form.files)
  }
  let meth = match (meth, params.get("_method")) {
    ("POST", Some(m)) if m.to_upper() is ("PATCH" | "PUT" | "DELETE") =>
      m.to_upper()
    // Answered as GET is; the server leaves the body out.
    ("HEAD", _) => "GET"
    _ => meth
  }
  { meth, path, params, headers, body, }
}

///|
pub fn Request::header(self : Request, name : String) -> String? {
  self.headers.get(name)
}

///|
pub fn Request::cookie(self : Request, name : String) -> String? {
  for pair in self.header("cookie").unwrap_or("").split(";") {
    let (key, value) = cut(strip(pair.to_owned()), "=")
    if key == name {
      return Some(unescape(value.unwrap_or(""), plus=false))
    }
  }
  None
}

///|
/// Whether another site's page may have sent this. Browsers say so in Sec-Fetch-Site; ones too old
/// to (Safari before 16.4) still send Origin with a form.
pub fn Request::is_forged(self : Request) -> Bool {
  if self.meth == "GET" {
    return false
  }
  match self.header("sec-fetch-site") {
    Some(site) => !(site is ("same-origin" | "none"))
    None =>
      match self.header("origin") {
        None => false
        Some(origin) => {
          let host = cut(origin, "://").1.unwrap_or(origin)
          self.header("host") != Some(host) &&
          self.header("x-forwarded-host") != Some(host)
        }
      }
  }
}

///|
pub(all) struct Response {
  status : Int32
  headers : Array[(String, String)]
  body : String
  /// A file to send in place of `body`.
  file : String?
  /// Files to write before answering, such as one just sent.
  keep : Array[(String, Bytes)]
  /// Files that Typst needs besides `body`, its data.json: what each is called there, and where it is.
  print : Array[(String, String)]
  /// More of those, that came with the request.
  sent : Array[(String, Bytes)]
  /// The page to answer with (422) if Typst can't use what was sent.
  instead : String
  /// What to put in a ZIP to send in place of `body`: each file's name there, and where to get it.
  zip : Array[(String, Source)]
}

///|
pub(all) enum Source {
  Here(Bytes)
  /// On this machine's disk.
  File(String)
  /// In the cloud: its address, and how many bytes it has.
  Address(String, Int64)
}

///|
/// A ZIP to download.
pub fn Response::zip(
  name : String,
  files : Array[(String, Source)],
) -> Response {
  {
    ..Response::text(""),
    headers: [
      ("Content-Type", "application/zip"),
      ("Content-Disposition", "attachment; filename*=UTF-8''\{percent(name)}"),
      ("Cache-Control", "no-store"),
    ],
    zip: files,
  }
}

///|
/// Everything needed to make a PDF, as showcase's TypstHelper has it: the server adds the files.
pub fn Response::typst(
  data : Json,
  files : Array[(String, String)],
) -> Response {
  {
    status: 200,
    headers: [("Content-Type", "application/vnd.typst+json; charset=utf-8")],
    body: data.stringify(),
    file: None,
    keep: [],
    print: files,
    sent: [],
    instead: "",
    zip: [],
  }
}

///|
pub fn Response::html(body : Html, status~ : Int32 = 200) -> Response {
  {
    status,
    headers: [("Content-Type", "text/html; charset=utf-8")],
    body: body.text(),
    file: None,
    keep: [],
    print: [],
    sent: [],
    instead: "",
    zip: [],
  }
}

///|
pub fn Response::text(body : String, status~ : Int32 = 200) -> Response {
  {
    status,
    headers: [("Content-Type", "text/plain; charset=utf-8")],
    body,
    file: None,
    keep: [],
    print: [],
    sent: [],
    instead: "",
    zip: [],
  }
}

///|
pub fn Response::json(body : String, status~ : Int32 = 200) -> Response {
  {
    status,
    headers: [("Content-Type", "application/json; charset=utf-8")],
    body,
    file: None,
    keep: [],
    print: [],
    sent: [],
    instead: "",
    zip: [],
  }
}

///|
pub fn Response::file(file : String, kind : String) -> Response {
  {
    status: 200,
    headers: [("Content-Type", kind)],
    body: "",
    file: Some(file),
    keep: [],
    print: [],
    sent: [],
    instead: "",
    zip: [],
  }
}

///|
pub fn Response::redirect(to : String, status~ : Int32 = 302) -> Response {
  {
    status,
    headers: [("Location", to), ("Content-Type", "text/html; charset=utf-8")],
    body: "",
    file: None,
    keep: [],
    print: [],
    sent: [],
    instead: "",
    zip: [],
  }
}

///|
pub fn Response::with_header(
  self : Response,
  name : String,
  value : String,
) -> Response {
  { ..self, headers: [..self.headers, (name, value)], }
}

///|
pub fn Response::header(self : Response, name : String) -> String? {
  for h in self.headers {
    if h.0.to_lower() == name.to_lower() {
      return Some(h.1)
    }
  }
  None
}

///|
/// The cookie that carries a notice to the next page. It's readable and could be edited by the
/// person it belongs to, who would only be writing to themselves; pages escape it.
const NOTICE = "moon_river_notice"

///|
pub fn Response::with_notice(
  self : Response,
  text : String,
  root~ : String,
) -> Response {
  self.with_header(
    "Set-Cookie",
    "\{NOTICE}=\{percent(text)}; Path=\{root}/; Max-Age=60; HttpOnly; SameSite=Lax",
  )
}

///|
pub fn Request::notice(self : Request) -> String? {
  match self.cookie(NOTICE) {
    Some("") => None
    notice => notice
  }
}

///|
pub fn Response::without_notice(self : Response, root~ : String) -> Response {
  self.with_header(
    "Set-Cookie",
    "\{NOTICE}=; Path=\{root}/; Max-Age=0; HttpOnly; SameSite=Lax",
  )
}

///|
/// Asks the browser for a name and password.
pub fn ask_to_sign_in() -> Response {
  Response::text("Please sign in.\n", status=401).with_header(
    "WWW-Authenticate", "Basic realm=\"Application\"",
  )
}
