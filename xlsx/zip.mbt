///|
/// A ZIP of these files, as they are.
fn zip(files : Array[(String, String)]) -> Bytes {
  let out = Buffer()
  let index = Buffer()
  let table = crc_table()
  for file in files {
    let name = @utf8.encode(file.0)
    let data = @utf8.encode(file.1)
    let at = out.length()
    // What a file's entry and its line in the index both have. The date is January 1, 1980, the first there is.
    let about = Buffer()
    for n in ([20, 0x800, 0, 0, 0x21] : Array[Int32]) {
      two(about, n)
    }
    four(about, crc(table, data))
    four(about, data.length().reinterpret_as_uint())
    four(about, data.length().reinterpret_as_uint())
    two(about, name.length())
    two(about, 0)
    let about = about.to_bytes()
    out.write_bytesview(b"PK\x03\x04")
    out.write_bytesview(about)
    out.write_bytesview(name)
    out.write_bytesview(data)
    index.write_bytesview(b"PK\x01\x02")
    two(index, 20)
    index.write_bytesview(about)
    // No comment, on the first disk, and nothing special about it.
    for _ in 0..<3 {
      two(index, 0)
    }
    four(index, 0)
    four(index, at.reinterpret_as_uint())
    index.write_bytesview(name)
  }
  let start = out.length()
  let index = index.to_bytes()
  out.write_bytesview(index)
  out.write_bytesview(b"PK\x05\x06")
  for n in [0, 0, files.length(), files.length()] {
    two(out, n)
  }
  four(out, index.length().reinterpret_as_uint())
  four(out, start.reinterpret_as_uint())
  two(out, 0)
  out.to_bytes()
}

///|
fn two(out : Buffer, n : Int32) -> Unit {
  out.write_byte((n & 0xff).to_byte())
  out.write_byte(((n >> 8) & 0xff).to_byte())
}

///|
fn four(out : Buffer, n : UInt32) -> Unit {
  for i in 0..<4 {
    out.write_byte(((n >> (8 * i)) & 0xff).to_byte())
  }
}

///|
fn crc_table() -> Array[UInt32] {
  Array::makei(256, i => {
    let mut n = i.reinterpret_as_uint()
    for _ in 0..<8 {
      n = if (n & 1) == 1 { (n >> 1) ^ 0xedb88320 } else { n >> 1 }
    }
    n
  })
}

///|
fn crc(table : Array[UInt32], data : Bytes) -> UInt32 {
  let mut n = 0xffffffffU
  for b in data {
    n = table[((n ^ b.to_uint()) & 0xff).reinterpret_as_int()] ^ (n >> 8)
  }
  n ^ 0xffffffff
}
