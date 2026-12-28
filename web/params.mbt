///|
/// A file from a form.
pub(all) struct Upload {
  filename : String
  content_type : String
  data : Bytes
}

///|
/// A request's parameters, by the names Rails gives them: `name`, or `studio[name]`.
pub(all) struct Params {
  fields : Array[(String, String)]
  files : Array[(String, Upload)]
}

///|
/// The request can't be answered as sent (400).
pub(all) suberror BadRequest {
  BadRequest(String)
}

///|
pub fn Params::empty() -> Params {
  { fields: [], files: [], }
}

///|
/// The last value given, as in Rails; None if the name isn't there at all.
pub fn Params::get(self : Params, name : String) -> String? {
  let mut found = None
  for f in self.fields {
    if f.0 == name {
      found = Some(f.1)
    }
  }
  found
}

///|
pub fn Params::file(self : Params, name : String) -> Upload? {
  let mut found = None
  for f in self.files {
    if f.0 == name && f.1.filename != "" {
      found = Some(f.1)
    }
  }
  found
}

///|
/// Every file given by this name, as from an input that takes several.
pub fn Params::files(self : Params, name : String) -> Array[Upload] {
  self.files
  .iter()
  .filter(f => f.0 == name && f.1.filename != "")
  .map(f => f.1)
  .to_array()
}

///|
/// The fields of one model's form, `studio[...]`. Raises if there are none, as Rails' `expect`.
pub fn Params::expect(self : Params, model : String) -> Fields raise BadRequest {
  let prefix = "\{model}["
  if !self.fields.iter().any(f => f.0.has_prefix(prefix)) &&
    !self.files.iter().any(f => f.0.has_prefix(prefix)) {
    raise BadRequest(
      "param is missing or the value is empty or invalid: \{model}",
    )
  }
  { params: self, model, }
}

///|
struct Fields {
  params : Params
  model : String
}

///|
pub fn Fields::text(self : Fields, name : String) -> String? {
  self.params.get("\{self.model}[\{name}]")
}

///|
/// The fields of one model's form, or none.
pub fn Params::under(self : Params, model : String) -> Fields {
  { params: self, model, }
}

///|
/// The fields one level down: `person[options]` of `person`.
pub fn Fields::under(self : Fields, name : String) -> Fields {
  { params: self.params, model: "\{self.model}[\{name}]", }
}

///|
/// What the fields one level down are called, in the order they came: 0 and 1 of
/// `person[answers][0][id]` and `person[answers][1][id]`.
pub fn Fields::keys(self : Fields) -> Array[String] {
  let prefix = "\{self.model}["
  let seen : Map[String, Unit] = Map([])
  for f in self.params.fields {
    if f.0.strip_prefix(prefix) is Some(rest) {
      seen[cut(rest.to_owned(), "]").0] = ()
    }
  }
  seen.keys().to_array()
}

///|
/// Every value of a list, `option_ids[]`.
pub fn Params::all(self : Params, name : String) -> Array[String] {
  self.fields.filter(f => f.0 == "\{name}[]").map(f => f.1)
}

///|
pub fn Fields::file(self : Fields, name : String) -> Upload? {
  self.params.file("\{self.model}[\{name}]")
}

///|
/// An integer field: None if the form didn't have it, Some(None) if it was left blank. Text that
/// isn't a number is the number it starts with, or 0, as Rails casts it.
pub fn Fields::int(self : Fields, name : String) -> Int64?? {
  match self.text(name) {
    None => None
    Some(s) => Some(cast_int(s))
  }
}

///|
pub fn cast_int(s : String) -> Int64? {
  if is_blank(s) {
    return None
  }
  let mut n = 0L
  let mut minus = false
  for i, c in strip(s) {
    match c {
      '-' if i == 0 => minus = true
      '+' if i == 0 => ()
      '0'..<='9' => {
        // Past what a column holds: no such record, rather than a wrong one.
        guard n < 100_000_000_000_000_000L else { return Some(-1L) }
        n = n * 10L + (c.to_int() - '0').to_int64()
      }
      _ => break
    }
  }
  Some(if minus { -n } else { n })
}

///|
fn is_space(c : Char) -> Bool {
  c is (' ' | '\t' | '\n' | '\r' | '\u{0b}' | '\u{0c}')
}

///|
/// Rails' `blank?`: nothing but white space, Unicode's included.
pub fn is_blank(s : String) -> Bool {
  s
  .iter()
  .all(c => {
    is_space(c) ||
    c
    is ('\u{85}'
    | '\u{a0}'
    | '\u{1680}'
    | '\u{2000}'..<='\u{200a}'
    | '\u{2028}'
    | '\u{2029}'
    | '\u{202f}'
    | '\u{205f}'
    | '\u{3000}')
  })
}

///|
/// Ruby's `strip`: ASCII white space from both ends, and null characters.
pub fn strip(s : String) -> String {
  let cs = s.to_array()
  let mut from = 0
  let mut to = cs.length()
  while from < to && (is_space(cs[from]) || cs[from] == '\u{0}') {
    from += 1
  }
  while to > from && (is_space(cs[to - 1]) || cs[to - 1] == '\u{0}') {
    to -= 1
  }
  String::from_array(cs[from:to])
}

///|
fn hex(b : Byte) -> Int32? {
  match b {
    b'0'..<=b'9' => Some(b.to_int() - 48)
    b'a'..<=b'f' => Some(b.to_int() - 87)
    b'A'..<=b'F' => Some(b.to_int() - 55)
    _ => None
  }
}

///|
/// Undoes percent-encoding. `plus`: a plus sign is a space, as in forms and queries.
pub fn unescape(s : String, plus~ : Bool) -> String {
  let from = @utf8.encode(s)
  let out : Array[Byte] = []
  let mut i = 0
  while i < from.length() {
    match from[i] {
      b'%' if i + 2 < from.length() &&
        hex(from[i + 1]) is Some(a) &&
        hex(from[i + 2]) is Some(b) => {
        out.push((a * 16 + b).to_byte())
        i += 3
        continue
      }
      b'+' if plus => out.push(b' ')
      b => out.push(b)
    }
    i += 1
  }
  @utf8.decode_lossy(Bytes::from_array(out))
}

///|
/// Percent-encodes everything but letters, digits and `-._~`.
pub fn percent(s : String) -> String {
  let digits = "0123456789ABCDEF".to_array()
  let out = StringBuilder()
  for b in @utf8.encode(s) {
    match b {
      b'a'..<=b'z' | b'A'..<=b'Z' | b'0'..<=b'9' | b'-' | b'.' | b'_' | b'~' =>
        out.write_char(b.to_int().unsafe_to_char())
      _ => {
        out.write_char('%')
        out.write_char(digits[b.to_int() / 16])
        out.write_char(digits[b.to_int() % 16])
      }
    }
  }
  out.to_string()
}

///|
/// Splits `s` at the first `at`.
pub fn cut(s : String, at : String) -> (String, String?) {
  match s.find(at) {
    Some(i) => (s[:i].to_owned(), Some(s[i + at.length():].to_owned()))
    None => (s, None)
  }
}

///|
/// Reads `a=1&b=2`, from a query or a form.
pub fn parse_query(text : String) -> Array[(String, String)] {
  let out = []
  for pair in text.split("&") {
    if pair != "" {
      let (name, value) = cut(pair.to_owned(), "=")
      out.push(
        (unescape(name, plus=true), unescape(value.unwrap_or(""), plus=true)),
      )
    }
  }
  out
}

///|
fn find_bytes(all : Bytes, what : Bytes, from : Int32) -> Int32? {
  let last = all.length() - what.length()
  for i = from; i <= last; i = i + 1 {
    let mut same = true
    for j in 0..<what.length() {
      if all[i + j] != what[j] {
        same = false
        break
      }
    }
    if same {
      return Some(i)
    }
  }
  None
}

///|
/// A parameter of a header such as `form-data; name="a"; filename="b c.mp3"`. Browsers write a
/// quote in a file's name as %22.
fn header_param(header : String, name : String) -> String? {
  match header.find("; \{name}=\"") {
    Some(i) => {
      let rest = header[i + name.length() + 4:].to_owned()
      let (value, close) = cut(rest, "\"")
      if close is None {
        None
      } else {
        Some(value.replace_all(old="%22", new="\""))
      }
    }
    None =>
      match header.find("\{name}=") {
        Some(i) =>
          Some(strip(cut(header[i + name.length() + 1:].to_owned(), ";").0))
        None => None
      }
  }
}

///|
/// Reads a `multipart/form-data` body: the form's fields, and its files byte for byte.
pub fn parse_multipart(
  content_type : String,
  body : Bytes,
) -> Params raise BadRequest {
  guard header_param(content_type, "boundary") is Some(boundary) &&
    boundary != "" else {
    raise BadRequest("multipart body without a boundary")
  }
  let params = Params::empty()
  let mark = @utf8.encode("--\{boundary}")
  // Between parts the mark is on a line of its own, so its line break isn't the part's.
  let next = @utf8.encode("\r\n--\{boundary}")
  let blank : Bytes = b"\r\n\r\n"
  guard find_bytes(body, mark, 0) is Some(first) else {
    raise BadRequest("multipart body without its boundary")
  }
  let mut at = first + mark.length()
  while at + 1 < body.length() && !(body[at] == b'-' && body[at + 1] == b'-') {
    guard find_bytes(body, blank, at) is Some(head_end) &&
      find_bytes(body, next, head_end + 2) is Some(end) else {
      raise BadRequest("multipart body cut short")
    }
    let from = head_end + 4
    let data = if end > from { body[from:end].to_owned() } else { b"" }
    let mut name = None
    let mut filename = None
    let mut kind = "text/plain"
    for line in @utf8.decode_lossy(body[at:head_end]).split("\r\n") {
      let (key, value) = cut(line.to_owned(), ":")
      match (key.to_lower(), value) {
        ("content-disposition", Some(v)) => {
          name = header_param(v, "name")
          filename = header_param(v, "filename")
        }
        ("content-type", Some(v)) => kind = strip(v)
        _ => ()
      }
    }
    if name is Some(name) {
      match filename {
        Some(filename) =>
          params.files.push((name, { filename, content_type: kind, data, }))
        None => params.fields.push((name, @utf8.decode_lossy(data)))
      }
    }
    at = end + next.length()
  }
  params
}

///|
/// The fields of a JSON object, as text, and those of objects in it as a form names them:
/// `person[exclude_id]`. Those that are null are left out, and so are lists: no page sends any.
fn parse_json(body : Bytes) -> Array[(String, String)] raise BadRequest {
  // A script that only asks for something again says it's sending JSON, and sends nothing.
  if body.is_empty() {
    return []
  }
  let parsed = @json.parse(@utf8.decode_lossy(body)) catch {
    _ => raise BadRequest("the JSON can't be read")
  }
  let out = []
  if parsed is Object(fields) {
    json_fields(fields, name => name, out)
  }
  out
}

///|
fn json_fields(
  fields : Map[String, Json],
  called : (String) -> String,
  out : Array[(String, String)],
) -> Unit {
  for name, value in fields {
    let name = called(name)
    match value {
      String(text) => out.push((name, text))
      Number(n, ..) if n == n.floor() && n.abs() < 1.0e15 =>
        out.push((name, n.to_int64().to_string()))
      Number(n, ..) => out.push((name, n.to_string()))
      True => out.push((name, "true"))
      False => out.push((name, "false"))
      Object(inner) => json_fields(inner, key => "\{name}[\{key}]", out)
      _ => ()
    }
  }
}
