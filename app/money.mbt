///|
/// How the event's place writes numbers: what's between thousands, and before the cents.
fn Site::marks_in_numbers(self : Site) -> (String, String) {
  match self.locale {
    "de_DE" => (".", ",")
    "fr_CA" | "fr_FR" | "es_ES" | "it_IT" | "pl_PL" | "uk_UA" | "ro_RO" =>
      (" ", ",")
    _ => (",", ".")
  }
}

///|
/// An amount without its sign, and whether that's to be shown.
fn Site::digits(self : Site, amount : @db.Money) -> (String, Bool) {
  let (thousands, point) = self.marks_in_numbers()
  let cents = amount.cents.abs()
  // There's nothing smaller than a yen.
  let yen = self.locale == "ja_JP"
  let whole = if yen { (cents + 50) / 100 } else { cents / 100 }
  let digits = whole.to_string()
  let out = StringBuilder()
  for i, c in digits {
    if i > 0 && (digits.length() - i) % 3 == 0 {
      out.write_string(thousands)
    }
    out.write_char(c)
  }
  if !yen {
    out.write_string("\{point}\{(cents % 100).to_string().pad_start(2, '0')}")
  }
  (out.to_string(), amount.cents < 0 && (!yen || whole > 0))
}

///|
/// An amount without what it's in: 1,234.50
fn Site::amount(self : Site, amount : @db.Money) -> String {
  let (digits, minus) = self.digits(amount)
  if minus {
    "-\{digits}"
  } else {
    digits
  }
}

///|
/// An amount as the event's place writes it: $1,234.50, or 1 234,50 zł.
fn Site::currency(self : Site, amount : @db.Money) -> String {
  let (symbol, after, space) = match self.locale {
    "fr_CA" => ("$", true, " ")
    "fr_FR" | "es_ES" | "de_DE" => ("€", true, " ")
    "it_IT" => ("€", false, " ")
    "pl_PL" => ("zł", true, " ")
    "uk_UA" => ("₴", true, " ")
    "ro_RO" => ("lei", true, " ")
    "en_GB" => ("£", false, "")
    "ja_JP" => ("¥", false, "")
    _ => ("$", false, "")
  }
  let (number, minus) = self.digits(amount)
  let text = if after {
    "\{number}\{space}\{symbol}"
  } else {
    "\{symbol}\{space}\{number}"
  }
  if minus {
    "-\{text}"
  } else {
    text
  }
}

///|
/// A price in a form. None at all shows as 0.00.
fn price_text(price : @db.Money?) -> String {
  price.unwrap_or({ cents: 0, }).plain()
}
