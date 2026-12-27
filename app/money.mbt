///|
/// An amount as the event's place writes it: $1,234.50, or 1 234,50 zł.
fn Site::currency(self : Site, amount : @db.Money) -> String {
  let (thousands, point, symbol, after, space) = match self.locale {
    "fr_CA" => (" ", ",", "$", true, " ")
    "fr_FR" | "es_ES" => (" ", ",", "€", true, " ")
    "de_DE" => (".", ",", "€", true, " ")
    "it_IT" => (" ", ",", "€", false, " ")
    "pl_PL" => (" ", ",", "zł", true, " ")
    "uk_UA" => (" ", ",", "₴", true, " ")
    "ro_RO" => (" ", ",", "lei", true, " ")
    "en_GB" => (",", ".", "£", false, "")
    "ja_JP" => (",", ".", "¥", false, "")
    _ => (",", ".", "$", false, "")
  }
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
  let number = out.to_string()
  let text = if after {
    "\{number}\{space}\{symbol}"
  } else {
    "\{symbol}\{space}\{number}"
  }
  if amount.cents < 0 && (!yen || whole > 0) {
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
