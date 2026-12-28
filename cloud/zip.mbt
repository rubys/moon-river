///|
/// Writes a ZIP a piece at a time: what's in it needn't be in memory, or read yet. Nothing is compressed, as
/// songs are already, but it says "deflate" and stores blocks in that, since some readers that go from start to
/// end won't take a stored file whose checksum comes after it.
struct Zip {
  /// Everything put at the end, about each file.
  list : Buffer
  mut files : Int32
  mut at : Int64
  mut name : Bytes
  mut start : Int64
  mut size : Int64
  mut crc : UInt32
}

///|
/// The most that fits in one block.
pub const BLOCK = 65535

///|
pub fn Zip::new() -> Zip {
  { list: Buffer(), files: 0, at: 0, name: b"", start: 0, size: 0, crc: 0, }
}

///|
let crcs : FixedArray[UInt32] = FixedArray::makei(256, n => {
  for i = 0, c = n.reinterpret_as_uint(); i < 8; {
    continue i + 1, if (c & 1) == 1 { 0xedb88320U ^ (c >> 1) } else { c >> 1 }
  } nobreak {
    c
  }
})

///|
/// How long a ZIP of files with these names and sizes will be. None if it's more than a plain ZIP can be.
pub fn Zip::length(files : Array[(String, Int64)]) -> Int64? {
  let mut total = 22L
  for file in files {
    let name = @utf8.encode(file.0).length().to_int64()
    let blocks = @cmp.maximum(
      1L,
      (file.1 + BLOCK.to_int64() - 1) / BLOCK.to_int64(),
    )
    total += 30 + name + file.1 + blocks * 5 + 16 + 46 + name
  }
  if total < 0xffffffffL && files.length() < 0xffff {
    Some(total)
  } else {
    None
  }
}

///|
fn two(out : Buffer, n : Int32) -> Unit {
  out.write_byte(n.to_byte())
  out.write_byte((n >> 8).to_byte())
}

///|
fn four(out : Buffer, n : Int64) -> Unit {
  two(out, (n & 0xffff).to_int())
  two(out, ((n >> 16) & 0xffff).to_int())
}

///|
/// What a file's two headers both have.
fn Zip::about(
  self : Zip,
  out : Buffer,
  crc : UInt32,
  packed : Int64,
  size : Int64,
) -> Unit {
  two(out, 20)
  // The checksum and sizes come after the file, and names are in UTF-8.
  two(out, 0x0808)
  two(out, 8)
  // No time, on the first day there is: 1980-01-01.
  two(out, 0)
  two(out, 0x21)
  four(out, crc.to_uint64().reinterpret_as_int64())
  four(out, packed)
  four(out, size)
  two(out, self.name.length())
  two(out, 0)
}

///|
/// The start of a file.
pub fn Zip::open(self : Zip, name : String) -> Bytes {
  self.name = @utf8.encode(name)
  self.start = self.at
  self.size = 0
  self.crc = 0xffffffffU
  let out = Buffer()
  four(out, 0x04034b50)
  self.about(out, 0, 0, 0)
  out.write_bytes(self.name)
  self.at += out.length().to_int64()
  out.to_bytes()
}

///|
/// What goes before some of the file: BLOCK of it, or less if it's the `last`.
pub fn Zip::block(self : Zip, data : Bytes, last~ : Bool) -> Bytes {
  let mut crc = self.crc
  for i in 0..<data.length() {
    crc = crcs[((crc ^ data[i].to_uint()) & 0xff).reinterpret_as_int()] ^
      (crc >> 8)
  }
  self.crc = crc
  let n = data.length()
  self.size += n.to_int64()
  self.at += n.to_int64() + 5
  let out = Buffer()
  out.write_byte(if last { b'\x01' } else { b'\x00' })
  two(out, n)
  two(out, n ^ 0xffff)
  out.to_bytes()
}

///|
/// The end of a file, once its last block is written.
pub fn Zip::close(self : Zip) -> Bytes {
  let crc = self.crc ^ 0xffffffffU
  let packed = self.at - self.start - 30 - self.name.length().to_int64()
  let out = Buffer()
  four(out, 0x08074b50)
  four(out, crc.to_uint64().reinterpret_as_int64())
  four(out, packed)
  four(out, self.size)
  self.at += 16
  let list = self.list
  four(list, 0x02014b50)
  // Made on Unix: some readers would change the names of one made on DOS.
  two(list, 0x0314)
  self.about(list, crc, packed, self.size)
  // No comment, one disk, and a file that its owner can write and others can read.
  for _ in 0..<3 {
    two(list, 0)
  }
  four(list, 0x81a40000L)
  four(list, self.start)
  list.write_bytes(self.name)
  self.files += 1
  out.to_bytes()
}

///|
/// The end of the ZIP.
pub fn Zip::end(self : Zip) -> Bytes {
  let out = Buffer()
  out.write_bytes(self.list.to_bytes())
  let size = out.length().to_int64()
  four(out, 0x06054b50)
  four(out, 0)
  two(out, self.files)
  two(out, self.files)
  four(out, size)
  four(out, self.at)
  two(out, 0)
  self.at += out.length().to_int64()
  out.to_bytes()
}
