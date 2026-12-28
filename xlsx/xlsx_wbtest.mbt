///|
test "the check value that everyone's CRC-32 has" {
  assert_eq(crc(crc_table(), b"123456789"), 0xcbf43926U)
}

///|
test "columns" {
  assert_eq([0, 25, 26, 51, 52, 701, 702].map(column), [
    "A", "Z", "AA", "AZ", "BA", "ZZ", "AAA",
  ])
}

///|
test "names of sheets that Excel takes" {
  assert_eq(
    sheet_names([
      "Ann/Bea: [x]", "'", "Jo", "JO", "Maximiliano Featherstonehaugh-Cholmondeley",
      "Maximiliano Featherstonehaugh-Cholmondeley",
    ]),
    [
      "Ann Bea   x", "Sheet", "Jo", "JO (2)", "Maximiliano Featherstonehaugh-C",
      "Maximiliano Featherstoneha (2)",
    ],
  )
}

///|
test "numbers and text" {
  assert_eq([5.0, -3.0, 20.5].map(number), ["5", "-3", "20.5"])
  assert_eq(escaped("<A & \"B\">\u{1}\n"), "&lt;A &amp; &quot;B&quot;&gt;\n")
}
