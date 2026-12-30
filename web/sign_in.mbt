// Names and passwords, where Apache's `htpasswd` can't be run to check them.

///|
/// The name and password in an Authorization header.
pub fn basic(header : String) -> (String, String)? {
  guard header.strip_prefix("Basic ") is Some(coded) else { return None }
  let text = @utf8.decode_lossy(@base64.decode_lossy(coded.to_owned()))
  match cut(text, ":") {
    (name, Some(password)) => Some((strip(name), password))
    _ => None
  }
}

///|
const APR1 = "$apr1$"

///|
let apr1_letters : String = "./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

///|
/// What `htpasswd` writes for a password with this salt: MD5, a thousand times over.
pub fn apr1(password : String, salt : String) -> String {
  let word = @utf8.encode(password)
  let salted = @utf8.encode(salt)
  let first = md5(word + salted + word)
  let whole = Buffer()
  whole.write_bytesview(word)
  whole.write_bytesview(@utf8.encode(APR1))
  whole.write_bytesview(salted)
  for i in 0..<word.length() {
    whole.write_byte(first[i % 16])
  }
  for bits = word.length(); bits > 0; bits = bits >> 1 {
    whole.write_byte(if (bits & 1) == 1 { b'\x00' } else { word[0] })
  }
  let mut last = md5(whole.to_bytes())
  for i in 0..<1000 {
    let round = Buffer()
    round.write_bytesview(if i % 2 == 1 { word } else { last })
    if i % 3 != 0 {
      round.write_bytesview(salted)
    }
    if i % 7 != 0 {
      round.write_bytesview(word)
    }
    round.write_bytesview(if i % 2 == 1 { last } else { word })
    last = md5(round.to_bytes())
  }
  let out = StringBuilder()
  let put = (bits : Int32, count : Int32) => {
    for i in 0..<count {
      out.write_char(
        apr1_letters[(bits >> (6 * i)) & 63].to_int().unsafe_to_char(),
      )
    }
  }
  for i in 0..<5 {
    let third = if i == 4 { 5 } else { i + 12 }
    put(
      (last[i].to_int() << 16) |
      (last[i + 6].to_int() << 8) |
      last[third].to_int(),
      4,
    )
  }
  put(last[11].to_int(), 2)
  "\{APR1}\{salt}$\{out}"
}

///|
/// Whether a line of a password file is this name's, with this password. Showcase only ever writes one kind; any other
/// kind, or a line that's something else, is nobody's.
pub fn opens(line : String, name : String, password : String) -> Bool {
  guard line.strip_prefix("\{name}:") is Some(hash) &&
    hash.strip_prefix(APR1) is Some(rest) &&
    cut(rest.to_owned(), "$") is (salt, Some(_)) &&
    salt.length() <= 8 else {
    return false
  }
  // Every letter is looked at, whichever is wrong.
  let made = apr1(password, salt)
  let mut wrong = made.length() ^ hash.length()
  if wrong == 0 {
    for i in 0..<made.length() {
      wrong = wrong | (made[i].to_int() ^ hash[i].to_int())
    }
  }
  wrong == 0
}
