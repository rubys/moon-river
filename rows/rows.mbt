///|
/// A table's row. `bin/rows` writes these from the schema; the rest of this file is what they share.
pub(open) trait Row {
  fn table() -> String
  fn columns() -> Array[String]
  fn blank() -> Self
  fn read(ArrayView[@db.Value]) -> Self
  fn values(Self) -> Array[@db.Value]
}

///|
/// The columns to select for `read`: `studios."id", studios."name", ...`
fn list(of : String, columns : Array[String]) -> String {
  columns.map(c => "\{of}.\"\{c}\"").join(", ")
}

///|
/// The rows that `tail` picks: "WHERE studio_id = ? ORDER BY name".
pub fn[T : Row] select(
  db : @db.Db,
  tail : String,
  args : Array[@db.Value],
) -> Array[T] raise @db.SqlError {
  db
  .query(
    "SELECT \{list(T::table(), T::columns())} FROM \{T::table()} \{tail}",
    args,
  )
  .map(r => T::read(r))
}

///|
pub fn[T : Row] first(
  db : @db.Db,
  tail : String,
  args : Array[@db.Value],
) -> T? raise @db.SqlError {
  select(db, "\{tail} LIMIT 1", args).get(0)
}

///|
pub fn[T : Row] by_id(db : @db.Db, id : Int64) -> T? raise @db.SqlError {
  first(db, "WHERE id = ?", [Integer(id)])
}

///|
/// Saves a new row, with an id and times of its own unless `id` is set. Returns its id.
pub fn[T : Row] insert(db : @db.Db, row : T) -> Int64 raise @db.SqlError {
  let columns = T::columns()
  let now = (db.now)()
  let values = row
    .values()
    .mapi((i, v) => {
      match columns[i] {
        "id" if v == Integer(0) => @db.Null
        "created_at" | "updated_at" => @db.Text(now)
        _ => v
      }
    })
  db.exec(
    "INSERT INTO \{T::table()} (\{columns.map(c => "\"\{c}\"").join(", ")}) VALUES (\{columns.map(_ => "?").join(", ")})",
    values,
  )
  db.count("SELECT last_insert_rowid()", [])
}

///|
/// Saves the columns that differ from `was`, as Rails does: if none do, the row's time stays too.
/// Returns whether any did.
pub fn[T : Row] update(
  db : @db.Db,
  was : T,
  row : T,
) -> Bool raise @db.SqlError {
  let columns = T::columns()
  let (old, new) = (was.values(), row.values())
  let sets = []
  let args = []
  for i, c in columns {
    if c is ("id" | "created_at" | "updated_at") || old[i] == new[i] {
      continue
    }
    sets.push("\"\{c}\" = ?")
    args.push(new[i])
  }
  if sets.is_empty() {
    return false
  }
  if columns.contains("updated_at") {
    sets.push("updated_at = ?")
    args.push(Text((db.now)()))
  }
  args.push(old[0])
  db.exec("UPDATE \{T::table()} SET \{sets.join(", ")} WHERE id = ?", args)
  true
}
