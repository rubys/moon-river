///|
#derive(Eq, Debug)
pub(all) enum Value {
  Null
  Integer(Int64)
  Real(Double)
  Text(String)
}

///|
pub(all) suberror SqlError {
  SqlError(String)
}

///|
/// What a platform supplies: SQLite, one statement at a time.
pub(open) trait Sql {
  fn query(Self, String, Array[Value]) -> Array[Array[Value]] raise SqlError
  fn close(Self) -> Unit
}

///|
pub(all) struct Db {
  sql : &Sql
  /// The time as Rails stores it, in UTC: 2026-12-26 18:27:24.123456
  now : () -> String
}

///|
pub fn Db::query(
  self : Db,
  sql : String,
  args : Array[Value],
) -> Array[Array[Value]] raise SqlError {
  self.sql.query(sql, args)
}

///|
pub fn Db::exec(
  self : Db,
  sql : String,
  args : Array[Value],
) -> Unit raise SqlError {
  ignore(self.sql.query(sql, args))
}

///|
/// The first row's first column, if there's a row.
pub fn Db::value(
  self : Db,
  sql : String,
  args : Array[Value],
) -> Value raise SqlError {
  match self.query(sql, args) {
    [[v, ..], ..] => v
    _ => Null
  }
}

///|
pub fn Db::count(
  self : Db,
  sql : String,
  args : Array[Value],
) -> Int64 raise SqlError {
  self.value(sql, args).int().unwrap_or(0)
}

///|
/// Runs `f` in a transaction: all of it lands, or none. Foreign keys are checked at the end, so
/// rows can be removed in any order.
pub fn[T] Db::transaction(self : Db, f : () -> T raise) -> T raise {
  self.exec("BEGIN IMMEDIATE", [])
  errdefer (self.exec("ROLLBACK", []) catch { _ => () })
  self.exec("PRAGMA defer_foreign_keys = ON", [])
  let result = f()
  self.exec("COMMIT", [])
  result
}

///|
pub fn int(n : Int64) -> Value {
  Integer(n)
}

///|
pub fn opt_int(n : Int64?) -> Value {
  match n {
    Some(n) => Integer(n)
    None => Null
  }
}

///|
pub fn opt_text(s : String?) -> Value {
  match s {
    Some(s) => Text(s)
    None => Null
  }
}

///|
pub fn opt_real(x : Double?) -> Value {
  match x {
    Some(x) => Real(x)
    None => Null
  }
}

///|
pub fn bool(b : Bool) -> Value {
  Integer(if b { 1 } else { 0 })
}

///|
pub fn opt_bool(b : Bool?) -> Value {
  match b {
    Some(b) => bool(b)
    None => Null
  }
}

///|
pub fn Value::opt_bool(self : Value) -> Bool? {
  if self is Null {
    None
  } else {
    Some(self.bool())
  }
}

///|
pub fn Value::real(self : Value) -> Double? {
  match self {
    Integer(n) => Some(n.to_double())
    Real(x) => Some(x)
    _ => None
  }
}

///|
pub fn Value::int(self : Value) -> Int64? {
  match self {
    Integer(n) => Some(n)
    Real(x) => Some(x.to_int64())
    _ => None
  }
}

///|
/// Text, or a number as text: SQLite stores what it's given.
pub fn Value::text(self : Value) -> String? {
  match self {
    Text(s) => Some(s)
    Integer(n) => Some(n.to_string())
    Real(x) => Some(x.to_string())
    Null => None
  }
}

///|
pub fn Value::bool(self : Value) -> Bool {
  match self {
    Integer(n) => n != 0
    Text(s) => s is ("t" | "true" | "1")
    _ => false
  }
}
