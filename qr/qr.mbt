///|
/// QR codes, at the highest level of error correction, for text of up to 380 bytes. Of the eight
/// patterns a code can be drawn in, it picks the one that showcase's rqrcode gem does.
pub struct Code {
  size : Int32
  /// Row by row. None is a place still to be filled.
  dark : Array[Bool?]
}

///|
/// For versions 1 and up: how many blocks, the length of each, and how much of that is data, for
/// one or two kinds of block. (The tables are from the standard.)
let blocks : Array[Array[(Int32, Int32, Int32)]] = [
  [(1, 26, 9)],
  [(1, 44, 16)],
  [(2, 35, 13)],
  [(4, 25, 9)],
  [(2, 33, 11), (2, 34, 12)],
  [(4, 43, 15)],
  [(4, 39, 13), (1, 40, 14)],
  [(4, 40, 14), (2, 41, 15)],
  [(4, 36, 12), (4, 37, 13)],
  [(6, 43, 15), (2, 44, 16)],
  [(3, 36, 12), (8, 37, 13)],
  [(7, 42, 14), (4, 43, 15)],
  [(12, 33, 11), (4, 34, 12)],
  [(11, 36, 12), (5, 37, 13)],
  [(11, 36, 12), (7, 37, 13)],
  [(3, 45, 15), (13, 46, 16)],
  [(2, 42, 14), (17, 43, 15)],
  [(2, 42, 14), (19, 43, 15)],
  [(9, 39, 13), (16, 40, 14)],
  [(15, 43, 15), (10, 44, 16)],
]

///|
/// Where the small squares go, for each version.
let squares : Array[Array[Int32]] = [
  [],
  [6, 18],
  [6, 22],
  [6, 26],
  [6, 30],
  [6, 34],
  [6, 22, 38],
  [6, 24, 42],
  [6, 26, 46],
  [6, 28, 50],
  [6, 30, 54],
  [6, 32, 58],
  [6, 34, 62],
  [6, 26, 46, 66],
  [6, 26, 48, 70],
  [6, 26, 50, 74],
  [6, 30, 54, 78],
  [6, 30, 56, 82],
  [6, 30, 58, 86],
  [6, 34, 62, 90],
]

///|
/// The text as a QR code, or None if it's too long.
pub fn encode(text : String) -> Code? {
  let bytes = @utf8.encode(text)
  for i, kinds in blocks {
    let version = i + 1
    let room = kinds.iter().fold(init=0, (sum, b) => sum + b.0 * b.2) * 8
    let header = 4 + (if version < 10 { 8 } else { 16 })
    // rqrcode leaves one that would fit exactly to the next size.
    if header + bytes.length() * 8 < room {
      return Some(draw(version, codewords(bytes, version, kinds, room / 8)))
    }
  }
  None
}

///|
/// The text's bytes with their length, padding and error correction, in the order they're drawn.
fn codewords(
  text : Bytes,
  version : Int32,
  kinds : Array[(Int32, Int32, Int32)],
  room : Int32,
) -> Array[Int32] {
  // 0100 says that bytes follow; then how many, in 8 bits or 16.
  let nibbles = [4]
  let n = text.length()
  if version >= 10 {
    nibbles.append([(n >> 12) & 15, (n >> 8) & 15])
  }
  nibbles.append([(n >> 4) & 15, n & 15])
  for b in text {
    nibbles.append([b.to_int() >> 4, b.to_int() & 15])
  }
  nibbles.push(0)
  let data = []
  for i = 0; i < nibbles.length(); i = i + 2 {
    data.push(nibbles[i] * 16 + nibbles[i + 1])
  }
  let filled = data.length()
  while data.length() < room {
    data.push(if (data.length() - filled) % 2 == 0 { 0xEC } else { 0x11 })
  }
  let parts = []
  let checks = []
  let mut at = 0
  for kind in kinds {
    let (count, total, length) = kind
    for _ in 0..<count {
      let part = data[at:at + length].to_owned()
      parts.push(part)
      checks.push(correction(part, total - length))
      at += length
    }
  }
  [..interleave(parts), ..interleave(checks)]
}

///|
/// The first of each, then the second of each, and so on.
fn interleave(parts : Array[Array[Int32]]) -> Array[Int32] {
  let out = []
  let most = parts
    .iter()
    .fold(init=0, (m, p) => if p.length() > m { p.length() } else { m })
  for i in 0..<most {
    for p in parts {
      if i < p.length() {
        out.push(p[i])
      }
    }
  }
  out
}

///|
/// Multiplies in the field of 256 that Reed and Solomon's codes use.
fn times(a : Int32, b : Int32) -> Int32 {
  let mut product = 0
  let mut a = a
  let mut b = b
  while b > 0 {
    if b % 2 == 1 {
      product = product ^ a
    }
    a = a * 2
    if a > 255 {
      a = a ^ 0x11D
    }
    b = b / 2
  }
  product
}

///|
/// Reed-Solomon error correction: the remainder of the data over a polynomial with `count` roots.
fn correction(data : Array[Int32], count : Int32) -> Array[Int32] {
  // Its coefficients after the first, which is 1.
  let divisor = Array::make(count, 0)
  divisor[count - 1] = 1
  let mut root = 1
  for _ in 0..<count {
    for j in 0..<count {
      divisor[j] = times(divisor[j], root) ^
        (if j + 1 < count { divisor[j + 1] } else { 0 })
    }
    root = times(root, 2)
  }
  let left = Array::make(count, 0)
  for b in data {
    let factor = b ^ left[0]
    for j in 0..<count {
      left[j] = (if j + 1 < count { left[j + 1] } else { 0 }) ^
        times(divisor[j], factor)
    }
  }
  left
}

///|
fn Code::set(self : Code, row : Int32, col : Int32, dark : Bool) -> Unit {
  self.dark[row * self.size + col] = Some(dark)
}

///|
/// Whether the square at `row` and `col` is dark.
pub fn Code::at(self : Code, row : Int32, col : Int32) -> Bool {
  self.dark[row * self.size + col] == Some(true)
}

///|
fn draw(version : Int32, data : Array[Int32]) -> Code {
  let size = version * 4 + 17
  let frame : Code = { size, dark: Array::make(size * size, None), }
  // The big squares in three corners, each with a light border.
  for corner in [(0, 0), (size - 7, 0), (0, size - 7)] {
    for r in -1..<=7 {
      for c in -1..<=7 {
        let (row, col) = (corner.0 + r, corner.1 + c)
        if row >= 0 && row < size && col >= 0 && col < size {
          let ring = larger((r - 3).abs(), (c - 3).abs())
          frame.set(row, col, ring <= 1 || ring == 3)
        }
      }
    }
  }
  for row in squares[version - 1] {
    for col in squares[version - 1] {
      if frame.dark[row * size + col] is None {
        for r in -2..<=2 {
          for c in -2..<=2 {
            frame.set(row + r, col + c, larger(r.abs(), c.abs()) != 1)
          }
        }
      }
    }
  }
  for i in 8..<(size - 8) {
    frame.set(i, 6, i % 2 == 0)
    frame.set(6, i, i % 2 == 0)
  }
  // The gem scores each pattern with the squares that name it left light.
  let mut best = 0
  let mut least = 0.0
  for pattern in 0..<8 {
    let points = frame.fill(version, data, pattern, trial=true).penalty()
    if pattern == 0 || points < least {
      best = pattern
      least = points
    }
  }
  frame.fill(version, data, best, trial=false)
}

///|
fn larger(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// `value` with its remainder over `by` after it, so that a reader can tell if it's damaged.
fn with_check(value : Int32, by : Int32, bits : Int32) -> Int32 {
  let mut left = value << bits
  for i = 17; i >= bits; i = i - 1 {
    if ((left >> i) & 1) == 1 {
      left = left ^ (by << (i - bits))
    }
  }
  (value << bits) | left
}

///|
fn Code::fill(
  self : Code,
  version : Int32,
  data : Array[Int32],
  pattern : Int32,
  trial~ : Bool,
) -> Code {
  let size = self.size
  let code : Code = { size, dark: self.dark.copy(), }
  // 2 is the highest level of correction.
  let format = with_check((2 << 3) | pattern, 0x537, 10) ^ 0x5412
  for i in 0..<15 {
    let dark = !trial && ((format >> i) & 1) == 1
    let row = if i < 6 { i } else if i < 8 { i + 1 } else { size - 15 + i }
    code.set(row, 8, dark)
    let col = if i < 8 { size - i - 1 } else if i < 9 { 15 - i } else { 14 - i }
    code.set(8, col, dark)
  }
  code.set(size - 8, 8, !trial)
  if version >= 7 {
    let bits = with_check(version, 0x1F25, 12)
    for i in 0..<18 {
      let dark = !trial && ((bits >> i) & 1) == 1
      code.set(i / 3, i % 3 + size - 11, dark)
      code.set(i % 3 + size - 11, i / 3, dark)
    }
  }
  // Up and down two columns at a time, from the right, stepping over the dotted column.
  let mut bit = 0
  let mut up = true
  for right = size - 1; right > 0; right = right - 2 {
    let right = if right <= 6 { right - 1 } else { right }
    for step in 0..<size {
      let row = if up { size - 1 - step } else { step }
      for col in [right, right - 1] {
        if code.dark[row * size + col] is None {
          let on = bit / 8 < data.length() &&
            ((data[bit / 8] >> (7 - bit % 8)) & 1) == 1
          code.set(row, col, on != flips(pattern, row, col))
          bit += 1
        }
      }
    }
    up = !up
  }
  code
}

///|
/// Whether a pattern turns this square over.
fn flips(pattern : Int32, i : Int32, j : Int32) -> Bool {
  match pattern {
    0 => (i + j) % 2 == 0
    1 => i % 2 == 0
    2 => j % 3 == 0
    3 => (i + j) % 3 == 0
    4 => (i / 2 + j / 3) % 2 == 0
    5 => i * j % 2 + i * j % 3 == 0
    6 => (i * j % 2 + i * j % 3) % 2 == 0
    _ => (i * j % 3 + (i + j) % 2) % 2 == 0
  }
}

///|
/// How hard it would be to read, as the gem reckons it.
fn Code::penalty(self : Code) -> Double {
  let n = self.size
  let at = (r, c) => self.at(r, c)
  let mut points = 0
  let mut dark = 0
  for r in 0..<n {
    for c in 0..<n {
      let here = at(r, c)
      if here {
        dark += 1
      }
      // Crowds of one colour.
      let mut same = 0
      for dr in -1..<=1 {
        for dc in -1..<=1 {
          let (row, col) = (r + dr, c + dc)
          if (dr != 0 || dc != 0) &&
            row >= 0 &&
            row < n &&
            col >= 0 &&
            col < n &&
            at(row, col) == here {
            same += 1
          }
        }
      }
      if same > 5 {
        points += same - 2
      }
      // Blocks of four.
      if r + 1 < n &&
        c + 1 < n &&
        at(r + 1, c) == here &&
        at(r, c + 1) == here &&
        at(r + 1, c + 1) == here {
        points += 3
      }
      // What looks like a corner's big square.
      if c + 6 < n && looks_like_corner(i => at(r, c + i)) {
        points += 40
      }
      if r + 6 < n && looks_like_corner(i => at(r + i, c)) {
        points += 40
      }
    }
  }
  let share = dark.to_double() / (n * n).to_double()
  points.to_double() + (100.0 * share - 50.0).abs() / 5.0 * 10.0
}

///|
fn looks_like_corner(at : (Int32) -> Bool) -> Bool {
  at(0) && !at(1) && at(2) && at(3) && at(4) && !at(5) && at(6)
}

///|
/// The picture, as showcase draws it. `module_`: how wide its smallest square is.
pub fn Code::svg(self : Code, module_~ : Int32 = 11) -> String {
  let out = StringBuilder()
  let side = self.size * module_
  out.write_string(
    "<?xml version=\"1.0\" standalone=\"yes\"?><svg version=\"1.1\" xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" xmlns:ev=\"http://www.w3.org/2001/xml-events\" viewBox=\"0 0 \{side} \{side}\" shape-rendering=\"crispEdges\">",
  )
  for row in 0..<self.size {
    for col in 0..<self.size {
      if self.at(row, col) {
        out.write_string(
          "<rect width=\"\{module_}\" height=\"\{module_}\" x=\"\{col * module_}\" y=\"\{row * module_}\" fill=\"#000\"/>",
        )
      }
    }
  }
  out.write_string("</svg>")
  out.to_string()
}
