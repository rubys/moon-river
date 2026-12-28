///|
priv struct Native {
  conn : @sqlite3.Connection
}

///|
impl @db.Sql for Native with fn query(self, sql, args) {
  try {
    let stmt = self.conn.prepare(sql)
    defer (stmt.finalize() catch { _ => () })
    for i, a in args {
      let v : @sqlite3.Value = match a {
        Null => Null
        Integer(n) => Integer(n)
        Real(x) => Real(x)
        Text(s) => Text(s)
      }
      stmt.bind(index=i + 1, v)
    }
    let rows = []
    while stmt.step() {
      rows.push(
        Array::makei(stmt.column_count(), i => {
          match (stmt.column(index=i) : @sqlite3.Value) {
            Null => @db.Null
            Integer(n) => Integer(n)
            Real(x) => Real(x)
            Text(s) => Text(s)
            Blob(_) => Null
          }
        }),
      )
    }
    rows
  } catch {
    @sqlite3.SqliteError(msg~, ..) => raise @db.SqlError(msg)
  }
}

///|
impl @db.Sql for Native with fn close(self) {
  self.conn.close() catch {
    _ => ()
  }
}

///|
/// Opens a database as Rails does: foreign keys checked, and up to five seconds' wait for a
/// writer, since Rails may be serving the same file. Not in WAL mode, which the file remembers:
/// what's in the file is all there is to copy.
pub fn open(path : String) -> @db.Db raise {
  let sql : &@db.Sql = Native::{ conn: @sqlite3.Connection::open(path), }
  for
    pragma in [
      "busy_timeout = 5000", "foreign_keys = ON", "journal_mode = DELETE",
    ] {
    ignore(sql.query("PRAGMA \{pragma}", []))
  }
  let now = () => {
    // Rails keeps six places; SQLite's clock has three.
    match
      (sql.query("SELECT strftime('%Y-%m-%d %H:%M:%f000', 'now')", []) catch {
        _ => []
      }) {
      [[Text(t)]] => t
      _ => ""
    }
  }
  { sql, now, }
}
