///|
/// The dances, and the categories of the agenda their heats belong to.
priv struct Agenda {
  dances : Map[Int64, @rows.Dance]
  categories : Map[Int64, @rows.Category]
  /// A category's later parts, by where they start.
  parts : Map[Int64, Array[@rows.CatExtension]]
}

///|
/// A category of the agenda, or a later part of one.
#derive(Eq)
priv struct Part {
  category : Int64
  extension : Int64?
  name : String
}

///|
/// What decides a heat's category. `pro`: no student is in it.
priv struct Placed {
  number : Double
  category : String
  dance : Int64
  pro : Bool
  /// A solo's own category, if it was given one.
  own : Int64?
}

///|
/// SQL for `Placed.pro`, where `e` is the entry and `l` and `f` its people. A formation's entry has
/// nobody as either, and goes by who's in the formation.
const PRO =
  #|(CASE WHEN l.type = 'Professional' THEN f.type
  #|  WHEN l.id = 0 AND f.id = 0 THEN
  #|    CASE WHEN EXISTS (SELECT 1 FROM solos s1 JOIN formations fo ON fo.solo_id = s1.id JOIN people fp ON fp.id = fo.person_id
  #|      WHERE fp.type = 'Student' AND s1.heat_id = (SELECT min(h1.id) FROM heats h1 WHERE h1.entry_id = e.id)) THEN 'Student' END
  #|  WHEN l.id = 0 THEN f.type
  #|  ELSE l.type END IS NOT 'Student')

///|
fn agenda(db : @db.Db) -> Agenda raise {
  let dances : Array[@rows.Dance] = @rows.select(db, "ORDER BY id", [])
  let categories : Array[@rows.Category] = @rows.select(db, "ORDER BY id", [])
  let later : Array[@rows.CatExtension] = @rows.select(
    db,
    "ORDER BY start_heat, id",
    [],
  )
  let parts : Map[Int64, Array[@rows.CatExtension]] = Map([])
  for x in later {
    parts.get_or_init(x.category_id, () => []).push(x)
  }
  {
    dances: Map::from_iter(dances.iter().map(d => (d.id, d))),
    categories: Map::from_iter(categories.iter().map(c => (c.id, c))),
    parts,
  }
}

///|
/// The category a dance's heats of this kind are in, before looking at its parts.
fn category_of(dance : @rows.Dance, heat : Placed) -> Int64? {
  let pick = (pro : Int64?, other : Int64?) => {
    if heat.pro && pro is Some(_) {
      pro
    } else {
      other
    }
  }
  match heat.category {
    _ if dance.heat_length is Some(_) =>
      pick(dance.pro_multi_category_id, dance.multi_category_id)
    "Multi" => pick(dance.pro_multi_category_id, dance.multi_category_id)
    "Open" => pick(dance.pro_open_category_id, dance.open_category_id)
    "Solo" =>
      if heat.own is Some(_) {
        heat.own
      } else {
        pick(dance.pro_solo_category_id, dance.solo_category_id)
      }
    _ => pick(dance.pro_closed_category_id, dance.closed_category_id)
  }
}

///|
/// `Heat#base_dance_category`: the category a heat is in, whichever part of it.
fn Agenda::category(self : Agenda, heat : Placed) -> @rows.Category? {
  guard self.dances.get(heat.dance) is Some(dance) else { return None }
  let known = id => id is Some(id) && self.categories.contains(id)
  let mut id = category_of(dance, heat)
  if !known(id) && dance.order.unwrap_or(0) < 0 {
    // One of the dances a split makes. Those take after the dance they came from.
    let whole = self.dances
      .values()
      .find_first(d => d.name == dance.name && d.order.unwrap_or(-1) >= 0)
    if whole is Some(whole) {
      id = category_of(whole, heat)
    }
  }
  id.bind(id => self.categories.get(id))
}

///|
/// `Heat#dance_category`: where in the agenda a heat is.
fn Agenda::place(self : Agenda, heat : Placed) -> Part? {
  guard self.category(heat) is Some(category) else { return None }
  let id = category.id
  let first : Part = { category: id, extension: None, name: category.name, }
  if @web.is_blank(category.split.unwrap_or("")) {
    return Some(first)
  }
  let parts = self.parts.get(id).unwrap_or([])
  guard parts is [{ start_heat: Some(_), .. }, ..] else { return Some(first) }
  let mut at = first
  for x in parts {
    if x.start_heat is Some(start) && heat.number >= start.to_double() {
      at = {
        category: id,
        extension: Some(x.id),
        name: part_name(category, x),
      }
    }
  }
  Some(at)
}

///|
/// A heat's number as it's shown: 12, or 12.5.
fn number_text(n : Double) -> String {
  if is_whole(n) {
    n.to_int64().to_string()
  } else {
    n.to_string()
  }
}

///|
fn is_whole(n : Double) -> Bool {
  n == n.to_int64().to_double()
}

///|
/// Which part of its category a later part is, as it's shown and in links.
fn part_text(part : @rows.CatExtension) -> String {
  part.part.map(n => n.to_string()).unwrap_or("")
}

///|
fn part_name(category : @rows.Category, part : @rows.CatExtension) -> String {
  "\{category.name} - Part \{part_text(part)}"
}
