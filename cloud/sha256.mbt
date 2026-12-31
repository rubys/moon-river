///|
let rounds : Array[UInt32] = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
  0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
  0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
  0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
  0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
  0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
  0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
  0xc67178f2,
]

///|
fn turn(x : UInt32, n : Int32) -> UInt32 {
  (x >> n) | (x << (32 - n))
}

///|
/// SHA-256 (FIPS 180-4).
pub fn sha256(data : Bytes) -> Bytes {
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
      ((bits >> ((total - 1 - i) * 8)) & 0xffUL).to_uint()
    } else {
      0U
    }
  }
  let state : Array[UInt32] = [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
    0x5be0cd19,
  ]
  let w = Array::make(64, 0U)
  for block = 0; block < total; block = block + 64 {
    for i in 0..<16 {
      let j = block + i * 4
      w[i] = (at(j) << 24) | (at(j + 1) << 16) | (at(j + 2) << 8) | at(j + 3)
    }
    for i in 16..<64 {
      let (a, b) = (w[i - 15], w[i - 2])
      w[i] = w[i - 16] +
        (turn(a, 7) ^ turn(a, 18) ^ (a >> 3)) +
        w[i - 7] +
        (turn(b, 17) ^ turn(b, 19) ^ (b >> 10))
    }
    let s = state.copy()
    for i in 0..<64 {
      let (a, e) = (s[0], s[4])
      let one = s[7] +
        (turn(e, 6) ^ turn(e, 11) ^ turn(e, 25)) +
        ((e & s[5]) ^ (e.lnot() & s[6])) +
        rounds[i] +
        w[i]
      let two = (turn(a, 2) ^ turn(a, 13) ^ turn(a, 22)) +
        ((a & s[1]) ^ (a & s[2]) ^ (s[1] & s[2]))
      for j = 7; j > 0; j = j - 1 {
        s[j] = s[j - 1]
      }
      s[4] += one
      s[0] = one + two
    }
    for i in 0..<8 {
      state[i] += s[i]
    }
  }
  Bytes::makei(32, i => ((state[i / 4] >> (24 - i % 4 * 8)) & 0xff).to_byte())
}

///|
/// HMAC with SHA-256 (RFC 2104).
pub fn hmac(key : Bytes, text : Bytes) -> Bytes {
  let key = if key.length() > 64 { sha256(key) } else { key }
  let pad = (by : Byte) => {
    Bytes::makei(64, i => (if i < key.length() { key[i] } else { b'\x00' }) ^ by)
  }
  sha256(pad(b'\x5c') + sha256(pad(b'\x36') + text))
}

///|
pub fn hex(data : Bytes) -> String {
  let out = StringBuilder()
  for b in data {
    let digit = (n : Int32) => {
      out.write_char("0123456789abcdef"[n].unsafe_to_char())
    }
    digit(b.to_int() / 16)
    digit(b.to_int() % 16)
  }
  out.to_string()
}
