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
