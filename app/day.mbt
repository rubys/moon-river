///|
let months : Array[String] = [
  "january", "february", "march", "april", "may", "june", "july", "august", "september",
  "october", "november", "december",
]

///|
/// The first day of an event whose date is free text, as 2025-03-07 (`Event#first_day`). None if it
/// has no year: a guess could be years off.
fn first_day(text : String) -> String? {
  let numbers : Array[Int32] = []
  // How many digits each has, and what's before it.
  let digits : Array[Int32] = []
  let before : Array[String] = []
  let mut month = None
  let mut gap = ""
  let mut word = ""
  let end_word = () => {
    if word.length() > 2 && month is None {
      month = months
        .iter()
        .find_first(m => {
          m.has_prefix(word) || (word == "sept" && m == "september")
        })
        .bind(m => months.search(m))
        .map(i => i + 1)
    }
    word = ""
  }
  let mut in_number = false
  for c in text.to_lower() {
    if c is ('0'..<='9') {
      end_word()
      let n = c.to_int() - '0'.to_int()
      if in_number {
        let last = numbers.length() - 1
        // No date has a number this long.
        guard digits[last] < 8 else { return None }
        numbers[last] = numbers[last] * 10 + n
        digits[last] += 1
      } else {
        numbers.push(n)
        digits.push(1)
        before.push(gap)
        gap = ""
      }
      in_number = true
      continue
    }
    in_number = false
    gap = "\{gap}\{c}"
    if c is ('a'..<='z') {
      word = "\{word}\{c}"
    } else {
      end_word()
    }
  }
  end_word()
  if month is Some(month) {
    guard digits.search(4) is Some(year) &&
      digits
      .iter()
      .take(numbers.length())
      .mapi((i, d) => (i, d))
      .find_first(x => x.1 < 3)
      is Some((day, _)) else {
      return None
    }
    return day_text(numbers[year], month, numbers[day])
  }
  guard numbers is [a, b, c, ..] &&
    before is [_, "-" | "/" | "." as sep, "-" | "/" | ".", ..] else {
    return None
  }
  if digits[0] == 4 {
    return day_text(a, b, c)
  }
  let year = if digits[2] < 3 { 2000 + c } else { c }
  // 3/15/25 has the month first, unless it can't be one; 15.3.2025 the day.
  if sep == "." || a > 12 {
    day_text(year, b, a)
  } else {
    day_text(year, a, b)
  }
}

///|
/// 2025-03-07, if there is such a day.
fn day_text(year : Int32, month : Int32, day : Int32) -> String? {
  let days = match month {
    2 if year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) => 29
    2 => 28
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
  guard month is (1..<=12) && day > 0 && day <= days && year > 999 else {
    return None
  }
  let two = n => if n < 10 { "0\{n}" } else { "\{n}" }
  Some("\{year}-\{two(month)}-\{two(day)}")
}

///|
/// The days of an event, as 2025-03-07. A date without a year has none.
fn days_of(date : String) -> Array[String] {
  if blank(Some(date)) {
    return []
  }
  let (from, to) = @web.cut(date, " - ")
  guard to is Some(to) &&
    from.length() == 10 &&
    to.length() == 10 &&
    first_day(from) == Some(from) &&
    first_day(to) == Some(to) else {
    return first_day(date).map(day => [day]).unwrap_or([])
  }
  let list = []
  let mut day = from
  // No event is this long: a mistyped year shouldn't fill the page.
  while day.lexical_compare(to) <= 0 && list.length() < 366 {
    list.push(day)
    day = next_day(day)
  }
  list
}

///|
fn next_day(day : String) -> String {
  guard day.split("-").map(p => @web.cast_int(p.to_owned())).to_array()
    is [Some(y), Some(m), Some(d)] else {
    return day
  }
  let (y, m, d) = (y.to_int(), m.to_int(), d.to_int())
  match day_text(y, m, d + 1) {
    Some(next) => next
    None =>
      if m == 12 {
        "\{y + 1}-01-01"
      } else {
        day_text(y, m + 1, 1).unwrap_or(day)
      }
  }
}
