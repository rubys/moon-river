// What a request sent, as the log that's kept has it: server/logs.mbt, and object/home.mjs.

///|
/// Whether something by this name is nobody's business.
pub fn is_secret(name : String) -> Bool {
  let lower = name.to_lower()
  ["pass", "token", "secret", "signature", "credential"]
  .iter()
  .any(word => lower.contains(word))
}

///|
/// The most that's kept of what one request sent.
const SENT = 200_000

///|
/// What JSON says, without secrets, and whether there were any.
fn without_secrets(said : Json) -> (Json, Bool) {
  let mut had = false
  let clean = match said {
    Object(fields) => {
      let out : Map[String, Json] = Map([])
      for name, value in fields {
        out[name] = if is_secret(name) {
          had = true
          "-"
        } else {
          let (value, more) = without_secrets(value)
          had = had || more
          value
        }
      }
      Json::object(out)
    }
    Array(list) =>
      Json::array(
        list.map(value => {
          let (value, more) = without_secrets(value)
          had = had || more
          value
        }),
      )
    other => other
  }
  (clean, had)
}

///|
/// What a request sent, for the log that's kept: so that it can be sent again. And what isn't in there, in words.
pub fn Request::sent(self : Request, query : String) -> Map[String, Json] {
  let kind = cut(self.headers.get("content-type").unwrap_or(""), ";").0
  let left = []
  let sent = match kind {
    "application/json" => {
      let said = @utf8.decode_lossy(self.body)
      let (clean, had) = without_secrets(
        @json.parse(said) catch {
          _ => Json::null()
        },
      )
      if had {
        left.push("what's secret")
        clean.stringify()
      } else {
        said
      }
    }
    "application/x-www-form-urlencoded" | "multipart/form-data" => {
      // (Those of the address come first, and are in it.)
      let before = parse_query(query).length()
      let parts = []
      for i, field in self.params.fields {
        let (name, value) = field
        if i < before || name == "authenticity_token" {
          continue
        }
        if is_secret(name) {
          left.push("what's secret")
          parts.push("\{percent(name)}=-")
        } else {
          parts.push("\{percent(name)}=\{percent(value)}")
        }
      }
      for file in self.params.files {
        let (name, { filename, data, .. }) = file
        if filename != "" {
          left.push("\{name}, the file \{filename}, \{data.length()} bytes")
        }
      }
      parts.join("&")
    }
    _ => {
      if self.body.length() > 0 {
        left.push("\{self.body.length()} bytes of \{kind}")
      }
      ""
    }
  }
  let sent = if sent.length() > SENT {
    left.push("\{sent.length()} characters")
    ""
  } else {
    sent
  }
  {
    "sent": Json::string(sent),
    "sent_as": if kind == "application/json" {
      Json::string(kind)
    } else {
      "application/x-www-form-urlencoded"
    },
    "left_out": Json::string(left.join("; ")),
  }
}

///|
/// An address, without what would let someone else in.
pub fn clean(address : String) -> String {
  let (path, query) = cut(address, "?")
  // The link to a student's recordings is all that's needed to hear them.
  let path = match cut(path, "/recordings/student/") {
    (before, Some(rest)) => {
      let more = cut(rest, "/").1.map(more => "/" + more).unwrap_or("")
      "\{before}/recordings/student/-\{more}"
    }
    _ => path
  }
  let query = match query {
    None => ""
    Some(query) =>
      "?" +
      query
      .split("&")
      .map(part => {
        let (name, _) = cut(part.to_owned(), "=")
        if is_secret(name) {
          "\{name}=-"
        } else {
          part.to_owned()
        }
      })
      .join("&")
  }
  path + query
}
