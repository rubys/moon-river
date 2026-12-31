// Files in the cloud: Tigris, or anything else that's asked as Amazon's S3 is. An address that's signed lets
// whoever has it read, or write, one file for a while (AWS Signature Version 4, in the query).

///|
/// Where the files are, and who's asking.
pub(all) struct Cloud {
  /// Such as https://fly.storage.tigris.dev
  endpoint : String
  bucket : String
  region : String
  id : String
  secret : String
}

///|
/// An address for a file: `meth` is GET or PUT, `now` seconds since 1970, and `lasting` how many it's good for.
/// `headers`: those that have to come with the request, just as they are here. Their names are in small letters.
/// `query`: what else is asked, in the order of their names, which are in small letters too. A `key` of "" is the bucket.
pub fn Cloud::address(
  self : Cloud,
  meth : String,
  key : String,
  now~ : Int64,
  lasting~ : Int32,
  headers~ : Map[String, String] = Map([]),
  query~ : Array[(String, String)] = [],
) -> String {
  let (scheme, host) = match self.endpoint.split("://").to_array() {
    [scheme, host] => (scheme.to_owned(), host.trim_end(chars="/").to_owned())
    _ => ("https", self.endpoint)
  }
  // A machine that goes by a number has no names below its own.
  let numbered = host.iter().all(c => c is ('0'..<='9' | '.' | ':'))
  let (host, path) = if numbered {
    (host, "/\{self.bucket}/\{encoded(key, slash=false)}")
  } else {
    ("\{self.bucket}.\{host}", "/\{encoded(key, slash=false)}")
  }
  let at = moment(now)
  let day = at[:8].to_owned()
  let scope = "\{day}/\{self.region}/s3/aws4_request"
  let signed = [("host", host), ..headers.to_array()]
  signed.sort_by((a, b) => a.0.lexical_compare(b.0))
  let names = signed.map(h => h.0).join(";")
  // (Capitals come first.)
  let query = [
      ("X-Amz-Algorithm", "AWS4-HMAC-SHA256"),
      ("X-Amz-Credential", "\{self.id}/\{scope}"),
      ("X-Amz-Date", at),
      ("X-Amz-Expires", lasting.to_string()),
      ("X-Amz-SignedHeaders", names),
      ..query,
    ]
    .map(q => "\{q.0}=\{encoded(q.1)}")
    .join("&")
  let request = "\{meth}\n\{path}\n\{query}\n\{signed.map(h => "\{h.0}:\{h.1}\n").join("")}\n\{names}\nUNSIGNED-PAYLOAD"
  let bytes = (text : String) => @utf8.encode(text)
  let to_sign = "AWS4-HMAC-SHA256\n\{at}\n\{scope}\n\{hex(sha256(bytes(request)))}"
  let mut key = bytes("AWS4\{self.secret}")
  for part in [day, self.region, "s3", "aws4_request", to_sign] {
    key = hmac(key, bytes(part))
  }
  "\{scheme}://\{host}\{path}?\{query}&X-Amz-Signature=\{hex(key)}"
}

///|
/// `slash`: whether / is encoded too.
fn encoded(text : String, slash~ : Bool = true) -> String {
  let out = StringBuilder()
  for b in @utf8.encode(text) {
    match b.to_int().unsafe_to_char() {
      'A'..<='Z' | 'a'..<='z' | '0'..<='9' | '-' | '_' | '.' | '~' as c =>
        out.write_char(c)
      '/' if !slash => out.write_char('/')
      _ => out.write_string("%\{hex([b]).to_upper()}")
    }
  }
  out.to_string()
}

///|
/// 20261228T093000Z
pub fn moment(now : Int64) -> String {
  let two = (n : Int64) => n.to_string().pad_start(2, '0')
  let time = now % 86400
  // The day, as years that begin in March: https://howardhinnant.github.io/date_algorithms.html
  let z = now / 86400 + 719468
  let era = z / 146097
  let doe = z - era * 146097
  let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let doy = doe - (yoe * 365 + yoe / 4 - yoe / 100)
  let mp = (doy * 5 + 2) / 153
  let day = doy - (mp * 153 + 2) / 5 + 1
  let month = if mp < 10 { mp + 3 } else { mp - 9 }
  let year = yoe + era * 400 + (if month <= 2 { 1L } else { 0 })
  "\{year}\{two(month)}\{two(day)}T\{two(time / 3600)}\{two(time / 60 % 60)}\{two(time % 60)}Z"
}
