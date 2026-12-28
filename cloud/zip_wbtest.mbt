///|
test "a ZIP is as long as it was said to be" {
  let files = [
    ("Señor.txt", 0L),
    ("a", 1),
    ("b", BLOCK.to_int64()),
    ("c", BLOCK.to_int64() + 1),
  ]
  let zip = Zip::new()
  let mut length = 0
  for file in files {
    length += zip.open(file.0).length()
    let mut left = file.1.to_int()
    while true {
      let n = @cmp.minimum(left, BLOCK)
      left -= n
      length += zip.block(Bytes::make(n, b'x'), last=left == 0).length() + n
      if left == 0 {
        break
      }
    }
    length += zip.close().length()
  }
  length += zip.end().length()
  assert_eq(Zip::length(files), Some(length.to_int64()))
  assert_eq(Zip::length([("x", 0xffffffffL)]), None)
}
