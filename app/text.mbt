///|
/// Ruby's `downcase` for the letters of European names; MoonBit's `to_lower` only knows ASCII.
/// `bin/check-downcase` compares it with Ruby.
fn downcase(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    let n = c.to_int()
    let lower = if n < 0x80 {
      if c is ('A'..='Z') { n + 32 } else { n }
    } else if n is (0xC0..=0xDE) && n != 0xD7 {
      n + 32
    } else if n == 0x130 {
      // İ becomes an i and a dot above.
      out.write_char('i')
      0x307
    } else if n is (0x100..=0x137) || n is (0x14A..=0x177) {
      n | 1
    } else if n is (0x139..=0x148) || n is (0x179..=0x17E) {
      if n % 2 == 1 { n + 1 } else { n }
    } else if n == 0x178 {
      0xFF
    } else if n is (0x391..=0x3AB) && n != 0x3A2 {
      n + 32
    } else if n is (0x410..=0x42F) {
      n + 32
    } else if n is (0x400..=0x40F) {
      n + 80
    } else if n is (0x1E00..=0x1E95) || n is (0x1EA0..=0x1EFF) || n is (0x218..=0x21B) {
      n | 1
    } else {
      n
    }
    out.write_char(lower.unsafe_to_char())
  }
  out.to_string()
}
