///|
let lower_of : Map[Char, Char] = Map::from_iter(
  capitals.iter().zip(small_letters.iter()),
)

///|
/// Ruby's `downcase`. MoonBit's `to_lower` only knows ASCII, and names are sorted by this.
fn downcase(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    match c {
      'A'..<='Z' => out.write_char((c.to_int() + 32).unsafe_to_char())
      // The one that becomes two: an i and a dot above.
      'İ' => out.write_string("i\u{307}")
      _ =>
        out.write_char(
          if c < '\u{80}' {
            c
          } else {
            lower_of.get(c).unwrap_or(c)
          },
        )
    }
  }
  out.to_string()
}

///|
/// `Person#display_name`: names are kept as "Last, First" and shown as First Last.
fn display_name(name : String) -> String {
  let parts = names_of(name)
  if parts is [first, .. rest] {
    [..rest.to_owned(), first].join(" ")
  } else {
    ""
  }
}

///|
/// "Last, First" as its parts.
fn names_of(name : String) -> Array[String] {
  let parts = name
    .split(",")
    .to_array()
    .mapi((i, p) => {
      if i == 0 {
        p.to_owned()
      } else {
        p.trim_start(chars=" \t\r\n").to_owned()
      }
    })
  while parts is [.., ""] {
    ignore(parts.pop())
  }
  parts
}

///|
/// `Person#back_name`: short enough for a card, such as MariaS.
fn back_name(name : String) -> String {
  match names_of(name) {
    [last, .. rest] => {
      let first = rest.last().unwrap_or(last).replace_all(old=" ", new="")
      "\{String::from_iter(first.iter().take(6))}\{String::from_iter(last.iter().take(1))}"
    }
    [] => ""
  }
}
