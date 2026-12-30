///|
let md5_turns : Array[Int32] = [
  7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21,
]

///|
let md5_table : Array[UInt32] = Array::makei(64, i => {
  let x = @math.sin((i + 1).to_double()).abs() * 4294967296.0
  x.to_uint64().to_uint()
})

///|
/// MD5, which Active Storage keeps for each file and checks when it reads one.
pub fn md5(data : Bytes) -> Bytes {
  let n = data.length()
  // A 1, zeros, and the length in bits, to a whole number of blocks.
  let total = (n + 8) / 64 * 64 + 64
  let bits = n.to_uint64() * 8UL
  let at = i => {
    if i < n {
      data[i].to_uint()
    } else if i == n {
      0x80U
    } else if i >= total - 8 {
      ((bits >> ((i - (total - 8)) * 8)) & 0xffUL).to_uint()
    } else {
      0U
    }
  }
  let state : Array[UInt32] = [
    0x67452301U, 0xefcdab89U, 0x98badcfeU, 0x10325476U,
  ]
  let words = Array::make(16, 0U)
  for block = 0; block < total; block = block + 64 {
    for w in 0..<16 {
      let i = block + w * 4
      words[w] = at(i) |
        (at(i + 1) << 8) |
        (at(i + 2) << 16) |
        (at(i + 3) << 24)
    }
    let mut a = state[0]
    let mut b = state[1]
    let mut c = state[2]
    let mut d = state[3]
    for i in 0..<64 {
      let (f, g) = if i < 16 {
        ((b & c) | (b.lnot() & d), i)
      } else if i < 32 {
        ((d & b) | (d.lnot() & c), (5 * i + 1) % 16)
      } else if i < 48 {
        (b ^ c ^ d, (3 * i + 5) % 16)
      } else {
        (c ^ (b | d.lnot()), 7 * i % 16)
      }
      let sum = a + f + md5_table[i] + words[g]
      let turn = md5_turns[i / 16 * 4 + i % 4]
      a = d
      d = c
      c = b
      b = b + ((sum << turn) | (sum >> (32 - turn)))
    }
    state[0] = state[0] + a
    state[1] = state[1] + b
    state[2] = state[2] + c
    state[3] = state[3] + d
  }
  Bytes::makei(16, i => (state[i / 4] >> (i % 4 * 8)).to_byte())
}

///|
/// The part of a file that a `Range` header asks for: from and to, both included. Browsers ask for
/// parts of songs and films, and Safari won't play one otherwise. None if it's to be sent whole:
/// several parts, or something else that can't be read. Raises if there's no such part (416).
pub fn byte_range(
  header : String?,
  size : Int64,
) -> (Int64, Int64)? raise BadRange {
  guard header is Some(header) &&
    header.strip_prefix("bytes=") is Some(asked) &&
    !asked.contains(",") else {
    return None
  }
  let (from, to) = cut(strip(asked.to_owned()), "-")
  guard to is Some(to) && (from + to).iter().all(c => c is ('0'..<='9')) else {
    return None
  }
  let (from, to) = match (cast_int(from), cast_int(to)) {
    (Some(from), None) => (from, size - 1)
    (Some(from), Some(to)) => (from, if to < size { to } else { size - 1 })
    // The last so many.
    (None, Some(last)) => (if last < size { size - last } else { 0L }, size - 1)
    (None, None) => return None
  }
  if from < 0 || from > to {
    raise BadRange
  }
  Some((from, to))
}

///|
/// A part of a file past its end.
pub(all) suberror BadRange {
  BadRange
}
