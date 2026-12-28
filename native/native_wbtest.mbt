///|
test "a judge's offline work lands, native" {
  @props.check_all(() => open(":memory:").sql, count=1000)
}

///|
test "the order that lost scores is caught, native" {
  assert_true(@props.finds_old_bug(() => open(":memory:").sql, count=3000))
}

///|
/// The file itself remembers WAL. Copies of an event have only the file, not what's beside it.
test "a database that was in WAL mode isn't once opened, and keeps what it had" {
  let file = "/tmp/moon-river-wal-test.sqlite3"
  let before = @sqlite3.Connection::open(file)
  let sql : &@db.Sql = Native::{ conn: before, }
  ignore(sql.query("PRAGMA journal_mode = WAL", []))
  ignore(sql.query("DROP TABLE IF EXISTS marks", []))
  ignore(sql.query("CREATE TABLE marks (mark TEXT)", []))
  ignore(sql.query("INSERT INTO marks VALUES ('GH')", []))
  assert_true(sql.query("PRAGMA journal_mode", []) is [[Text("wal")]])
  sql.close()
  let db = open(file)
  assert_true(db.sql.query("PRAGMA journal_mode", []) is [[Text("delete")]])
  assert_true(db.sql.query("SELECT mark FROM marks", []) is [[Text("GH")]])
  db.sql.close()
}
