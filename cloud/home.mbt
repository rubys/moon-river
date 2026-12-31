// What's sent with an event's database, so that showcase, and what copies the bucket to the admin's machine, know it for
// newer than what they have. They go by the time that's written with it, to the second, and not by when it was stored.

///|
/// The header that says when a database was last changed, and the one that says which copy it was sent from.
pub const CHANGED = "x-amz-meta-last-modified"

///|
pub const WRITER = "x-amz-meta-writer"

///|
/// A time as showcase writes it there: 2026-12-28 09:30:00 UTC. `now` is seconds since 1970.
pub fn stamp(now : Int64) -> String {
  let at = moment(now)
  "\{at[:4]}-\{at[4:6]}-\{at[6:8]} \{at[9:11]}:\{at[11:13]}:\{at[13:15]} UTC"
}

///|
/// The second that a time says. Ruby writes parts of one too, which are left out.
pub fn seconds(stamp : String) -> Int64? {
  let digits = stamp.iter().take(19).collect()
  guard digits.length() == 19 && stamp.has_suffix(" UTC") else { return None }
  let number = (from : Int32, to : Int32) => {
    let mut n = 0L
    for i in from..<to {
      guard digits[i] is ('0'..<='9' as c) else { return None }
      n = n * 10 + (c.to_int() - 48).to_int64()
    }
    Some(n)
  }
  guard (digits[4], digits[7], digits[10], digits[13], digits[16])
    is ('-', '-', ' ', ':', ':') &&
    number(0, 4) is Some(year) &&
    number(5, 7) is Some(1L..<=12L as month) &&
    number(8, 10) is Some(1L..<=31L as day) &&
    number(11, 13) is Some(hour) &&
    number(14, 16) is Some(minute) &&
    number(17, 19) is Some(second) else {
    return None
  }
  // As in `moment`, the other way.
  let y = if month <= 2 { year - 1 } else { year }
  let era = y / 400
  let yoe = y - era * 400
  let mp = if month > 2 { month - 3 } else { month + 9 }
  let doy = (mp * 153 + 2) / 5 + day - 1
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
  let days = era * 146097 + doe - 719468
  Some(days * 86400 + hour * 3600 + minute * 60 + second)
}

///|
/// When to say a database was changed: now, but always later than what was said before, whatever the clocks say.
/// Two that say the same second are taken to be the same.
pub fn after(now : Int64, before : String) -> String {
  match seconds(before) {
    Some(then) if then >= now => stamp(then + 1)
    _ => stamp(now)
  }
}

///|
/// Where a host puts its copies of an event, for as long as it's that host's turn to have it. `turn` is its number and the
/// host, such as 1-iad. Nothing here is ever replaced, so a host whose turn is over can't be in the way of the next.
pub fn folder(name : String, turn : String) -> String {
  "history/\{name}/\{turn}/"
}

///|
/// The `n`th copy there. They're listed in this order.
pub fn copy(name : String, turn : String, n : Int32) -> String {
  "\{folder(name, turn)}\{n.to_string().pad_start(6, '0')}.sqlite3"
}

///|
/// What to ask the bucket for, to have a folder's copies after the `n`th listed.
pub fn listing(
  name : String,
  turn : String,
  n : Int32,
) -> Array[(String, String)] {
  let folder = folder(name, turn)
  let query = [("list-type", "2"), ("prefix", folder)]
  if n > 0 {
    query.push(("start-after", copy(name, turn, n)))
  }
  query
}

///|
/// The number of the last copy in a listing, or 0, and whether there's more to list.
pub fn newest(listing : String, folder : String) -> (Int32, Bool) {
  let mut last = 0
  for part in listing.split("<Key>").drop(1) {
    guard part.find("</Key>") is Some(end) &&
      part[:end].strip_prefix(folder) is Some(rest) &&
      rest.strip_suffix(".sqlite3") is Some(digits) &&
      digits.length() == 6 &&
      digits.iter().all(c => c is ('0'..<='9')) else {
      continue
    }
    let n = digits.iter().fold(init=0, (n, c) => n * 10 + c.to_int() - 48)
    last = @cmp.maximum(last, n)
  }
  (last, listing.contains("<IsTruncated>true<"))
}
