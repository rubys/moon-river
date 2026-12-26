///|
/// An amount in hundredths: showcase's `decimal(7,2)` columns, without rounding errors.
#derive(Eq, Debug, Compare)
pub(all) struct Money {
  cents : Int64
}

///|
/// As Rails' `number_to_currency(x, delimiter: '', unit: '')` shows it: 45.00
pub fn Money::plain(self : Money) -> String {
  let n = self.cents.abs()
  "\{if self.cents < 0 { "-" } else { "" }}\{n / 100}.\{(n % 100).to_string().pad_start(2, '0')}"
}

///|
pub fn Value::money(self : Value) -> Money? {
  match self {
    Null => None
    Integer(n) => Some({ cents: n * 100, })
    Real(x) => Some({ cents: (x * 100).round().to_int64(), })
    Text(s) => cast_money(s)
  }
}

///|
/// Whole amounts are stored as integers and others as reals, as SQLite does with Rails' decimals.
pub fn opt_money(m : Money?) -> Value {
  match m {
    None => Null
    Some(m) if m.cents % 100 == 0 => Integer(m.cents / 100)
    Some(m) => Real(m.cents.to_double() / 100)
  }
}

///|
/// Reads what was typed, as Rails casts it to a decimal of two places: blank is none, a half is
/// rounded away from zero, and text that isn't a number is the number it starts with, or 0.
pub fn cast_money(typed : String) -> Money? {
  if @web.is_blank(typed) {
    return None
  }
  let cs = @web.strip(typed).to_array()
  let mut i = 0
  let minus = cs is ['-', ..]
  if cs is ['-' | '+', ..] {
    i = 1
  }
  let digits : Array[Int64] = []
  // How many of `digits` are before the decimal point.
  let mut whole = 0
  let mut point = false
  while i < cs.length() {
    match cs[i] {
      '0'..<='9' as c => {
        digits.push((c.to_int() - '0').to_int64())
        if !point {
          whole += 1
        }
      }
      '.' if !point &&
        digits.length() > 0 &&
        i + 1 < cs.length() &&
        cs[i + 1] is ('0'..<='9') => point = true
      '.' if !point && digits.is_empty() => point = true
      // Ruby lets one underscore separate digits.
      '_' if i > 0 &&
        cs[i - 1] is ('0'..<='9') &&
        i + 1 < cs.length() &&
        cs[i + 1] is ('0'..<='9') => ()
      _ => break
    }
    i += 1
  }
  if digits.length() > 0 && i < cs.length() && cs[i] is ('e' | 'E') {
    let rest = String::from_array(cs[i + 1:])
    if rest.length() > 0 {
      let power = @web.cast_int(rest).unwrap_or(0)
      whole += (if power > 20 {
        20L
      } else if power < -20 {
        -20L
      } else {
        power
      }).to_int()
    }
  }
  let mut cents = 0L
  for k in 0..<(whole + 2) {
    let d = if k < digits.length() { digits[k] } else { 0 }
    guard cents < 10_000_000_000_000_000L else { break }
    cents = cents * 10 + d
  }
  let next = whole + 2
  if next >= 0 && next < digits.length() && digits[next] >= 5 {
    cents += 1
  }
  Some({ cents: if minus { -cents } else { cents }, })
}
