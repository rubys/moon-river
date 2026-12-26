// Written by bin/rows from showcase's db/schema.rb.

///|
/// A row of `action_text_rich_texts`.
#derive(Eq, Debug)
pub(all) struct ActionTextRichText {
  id : Int64
  body : String?
  created_at : String
  name : String
  record_id : Int64
  record_type : String
  updated_at : String
}

///|
pub impl Row for ActionTextRichText with fn table() {
  "action_text_rich_texts"
}

///|
pub impl Row for ActionTextRichText with fn columns() {
  ["id", "body", "created_at", "name", "record_id", "record_type", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for ActionTextRichText with fn blank() {
  {
    id: 0,
    body: None,
    created_at: "",
    name: "",
    record_id: 0,
    record_type: "",
    updated_at: "",
  }
}

///|
pub impl Row for ActionTextRichText with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    body: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    name: r[3].text().unwrap_or(""),
    record_id: r[4].int().unwrap_or(0),
    record_type: r[5].text().unwrap_or(""),
    updated_at: r[6].text().unwrap_or(""),
  }
}

///|
pub impl Row for ActionTextRichText with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.body),
    @db.Text(self.created_at),
    @db.Text(self.name),
    @db.Integer(self.record_id),
    @db.Text(self.record_type),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `active_storage_attachments`.
#derive(Eq, Debug)
pub(all) struct ActiveStorageAttachment {
  id : Int64
  blob_id : Int64
  created_at : String
  name : String
  record_id : Int64
  record_type : String
}

///|
pub impl Row for ActiveStorageAttachment with fn table() {
  "active_storage_attachments"
}

///|
pub impl Row for ActiveStorageAttachment with fn columns() {
  ["id", "blob_id", "created_at", "name", "record_id", "record_type"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for ActiveStorageAttachment with fn blank() {
  {
    id: 0,
    blob_id: 0,
    created_at: "",
    name: "",
    record_id: 0,
    record_type: "",
  }
}

///|
pub impl Row for ActiveStorageAttachment with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    blob_id: r[1].int().unwrap_or(0),
    created_at: r[2].text().unwrap_or(""),
    name: r[3].text().unwrap_or(""),
    record_id: r[4].int().unwrap_or(0),
    record_type: r[5].text().unwrap_or(""),
  }
}

///|
pub impl Row for ActiveStorageAttachment with fn values(self) {
  [
    Integer(self.id),
    @db.Integer(self.blob_id),
    @db.Text(self.created_at),
    @db.Text(self.name),
    @db.Integer(self.record_id),
    @db.Text(self.record_type),
  ]
}

///|
/// A row of `active_storage_blobs`.
#derive(Eq, Debug)
pub(all) struct ActiveStorageBlob {
  id : Int64
  byte_size : Int64
  checksum : String?
  content_type : String?
  created_at : String
  filename : String
  key : String
  metadata : String?
  service_name : String
}

///|
pub impl Row for ActiveStorageBlob with fn table() {
  "active_storage_blobs"
}

///|
pub impl Row for ActiveStorageBlob with fn columns() {
  [
    "id", "byte_size", "checksum", "content_type", "created_at", "filename", "key",
    "metadata", "service_name",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for ActiveStorageBlob with fn blank() {
  {
    id: 0,
    byte_size: 0,
    checksum: None,
    content_type: None,
    created_at: "",
    filename: "",
    key: "",
    metadata: None,
    service_name: "",
  }
}

///|
pub impl Row for ActiveStorageBlob with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    byte_size: r[1].int().unwrap_or(0),
    checksum: r[2].text(),
    content_type: r[3].text(),
    created_at: r[4].text().unwrap_or(""),
    filename: r[5].text().unwrap_or(""),
    key: r[6].text().unwrap_or(""),
    metadata: r[7].text(),
    service_name: r[8].text().unwrap_or(""),
  }
}

///|
pub impl Row for ActiveStorageBlob with fn values(self) {
  [
    Integer(self.id),
    @db.Integer(self.byte_size),
    @db.opt_text(self.checksum),
    @db.opt_text(self.content_type),
    @db.Text(self.created_at),
    @db.Text(self.filename),
    @db.Text(self.key),
    @db.opt_text(self.metadata),
    @db.Text(self.service_name),
  ]
}

///|
/// A row of `active_storage_variant_records`.
#derive(Eq, Debug)
pub(all) struct ActiveStorageVariantRecord {
  id : Int64
  blob_id : Int64
  variation_digest : String
}

///|
pub impl Row for ActiveStorageVariantRecord with fn table() {
  "active_storage_variant_records"
}

///|
pub impl Row for ActiveStorageVariantRecord with fn columns() {
  ["id", "blob_id", "variation_digest"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for ActiveStorageVariantRecord with fn blank() {
  { id: 0, blob_id: 0, variation_digest: "", }
}

///|
pub impl Row for ActiveStorageVariantRecord with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    blob_id: r[1].int().unwrap_or(0),
    variation_digest: r[2].text().unwrap_or(""),
  }
}

///|
pub impl Row for ActiveStorageVariantRecord with fn values(self) {
  [Integer(self.id), @db.Integer(self.blob_id), @db.Text(self.variation_digest)]
}

///|
/// A row of `age_costs`.
#derive(Eq, Debug)
pub(all) struct AgeCost {
  id : Int64
  age_id : Int64
  created_at : String
  heat_cost : @db.Money?
  multi_cost : @db.Money?
  solo_cost : @db.Money?
  updated_at : String
}

///|
pub impl Row for AgeCost with fn table() {
  "age_costs"
}

///|
pub impl Row for AgeCost with fn columns() {
  [
    "id", "age_id", "created_at", "heat_cost", "multi_cost", "solo_cost", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for AgeCost with fn blank() {
  {
    id: 0,
    age_id: 0,
    created_at: "",
    heat_cost: None,
    multi_cost: None,
    solo_cost: None,
    updated_at: "",
  }
}

///|
pub impl Row for AgeCost with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    age_id: r[1].int().unwrap_or(0),
    created_at: r[2].text().unwrap_or(""),
    heat_cost: r[3].money(),
    multi_cost: r[4].money(),
    solo_cost: r[5].money(),
    updated_at: r[6].text().unwrap_or(""),
  }
}

///|
pub impl Row for AgeCost with fn values(self) {
  [
    Integer(self.id),
    @db.Integer(self.age_id),
    @db.Text(self.created_at),
    @db.opt_money(self.heat_cost),
    @db.opt_money(self.multi_cost),
    @db.opt_money(self.solo_cost),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `ages`.
#derive(Eq, Debug)
pub(all) struct Age {
  id : Int64
  category : String?
  created_at : String
  description : String?
  updated_at : String
}

///|
pub impl Row for Age with fn table() {
  "ages"
}

///|
pub impl Row for Age with fn columns() {
  ["id", "category", "created_at", "description", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Age with fn blank() {
  { id: 0, category: None, created_at: "", description: None, updated_at: "", }
}

///|
pub impl Row for Age with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    category: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    description: r[3].text(),
    updated_at: r[4].text().unwrap_or(""),
  }
}

///|
pub impl Row for Age with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.category),
    @db.Text(self.created_at),
    @db.opt_text(self.description),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `answers`.
#derive(Eq, Debug)
pub(all) struct Answer {
  id : Int64
  answer_value : String?
  created_at : String
  person_id : Int64
  question_id : Int64
  updated_at : String
}

///|
pub impl Row for Answer with fn table() {
  "answers"
}

///|
pub impl Row for Answer with fn columns() {
  ["id", "answer_value", "created_at", "person_id", "question_id", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Answer with fn blank() {
  {
    id: 0,
    answer_value: None,
    created_at: "",
    person_id: 0,
    question_id: 0,
    updated_at: "",
  }
}

///|
pub impl Row for Answer with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    answer_value: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    person_id: r[3].int().unwrap_or(0),
    question_id: r[4].int().unwrap_or(0),
    updated_at: r[5].text().unwrap_or(""),
  }
}

///|
pub impl Row for Answer with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.answer_value),
    @db.Text(self.created_at),
    @db.Integer(self.person_id),
    @db.Integer(self.question_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `billables`.
#derive(Eq, Debug)
pub(all) struct Billable {
  id : Int64
  couples : Bool
  created_at : String
  name : String
  order : Int64?
  price : @db.Money?
  table_size : Int64?
  type_ : String?
  updated_at : String
}

///|
pub impl Row for Billable with fn table() {
  "billables"
}

///|
pub impl Row for Billable with fn columns() {
  [
    "id", "couples", "created_at", "name", "order", "price", "table_size", "type",
    "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Billable with fn blank() {
  {
    id: 0,
    couples: false,
    created_at: "",
    name: "",
    order: None,
    price: None,
    table_size: None,
    type_: None,
    updated_at: "",
  }
}

///|
pub impl Row for Billable with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    couples: r[1].bool(),
    created_at: r[2].text().unwrap_or(""),
    name: r[3].text().unwrap_or(""),
    order: r[4].int(),
    price: r[5].money(),
    table_size: r[6].int(),
    type_: r[7].text(),
    updated_at: r[8].text().unwrap_or(""),
  }
}

///|
pub impl Row for Billable with fn values(self) {
  [
    Integer(self.id),
    @db.bool(self.couples),
    @db.Text(self.created_at),
    @db.Text(self.name),
    @db.opt_int(self.order),
    @db.opt_money(self.price),
    @db.opt_int(self.table_size),
    @db.opt_text(self.type_),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `cat_extensions`.
#derive(Eq, Debug)
pub(all) struct CatExtension {
  id : Int64
  category_id : Int64
  created_at : String
  day : String?
  duration : Int64?
  order : Int64?
  part : Int64?
  start_heat : Int64?
  time : String?
  updated_at : String
}

///|
pub impl Row for CatExtension with fn table() {
  "cat_extensions"
}

///|
pub impl Row for CatExtension with fn columns() {
  [
    "id", "category_id", "created_at", "day", "duration", "order", "part", "start_heat",
    "time", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for CatExtension with fn blank() {
  {
    id: 0,
    category_id: 0,
    created_at: "",
    day: None,
    duration: None,
    order: None,
    part: None,
    start_heat: None,
    time: None,
    updated_at: "",
  }
}

///|
pub impl Row for CatExtension with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    category_id: r[1].int().unwrap_or(0),
    created_at: r[2].text().unwrap_or(""),
    day: r[3].text(),
    duration: r[4].int(),
    order: r[5].int(),
    part: r[6].int(),
    start_heat: r[7].int(),
    time: r[8].text(),
    updated_at: r[9].text().unwrap_or(""),
  }
}

///|
pub impl Row for CatExtension with fn values(self) {
  [
    Integer(self.id),
    @db.Integer(self.category_id),
    @db.Text(self.created_at),
    @db.opt_text(self.day),
    @db.opt_int(self.duration),
    @db.opt_int(self.order),
    @db.opt_int(self.part),
    @db.opt_int(self.start_heat),
    @db.opt_text(self.time),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `categories`.
#derive(Eq, Debug)
pub(all) struct Category {
  id : Int64
  ballrooms : Int64?
  cost_override : @db.Money?
  created_at : String
  day : String?
  duration : Int64?
  locked : Bool?
  max_heat_size : Int64?
  name : String
  order : Int64?
  pro : Bool
  routines : Bool?
  split : String?
  studio_cost_override : @db.Money?
  time : String?
  updated_at : String
  use_category_scoring : Bool
}

///|
pub impl Row for Category with fn table() {
  "categories"
}

///|
pub impl Row for Category with fn columns() {
  [
    "id", "ballrooms", "cost_override", "created_at", "day", "duration", "locked",
    "max_heat_size", "name", "order", "pro", "routines", "split", "studio_cost_override",
    "time", "updated_at", "use_category_scoring",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Category with fn blank() {
  {
    id: 0,
    ballrooms: None,
    cost_override: None,
    created_at: "",
    day: None,
    duration: None,
    locked: None,
    max_heat_size: None,
    name: "",
    order: None,
    pro: false,
    routines: None,
    split: None,
    studio_cost_override: None,
    time: None,
    updated_at: "",
    use_category_scoring: true,
  }
}

///|
pub impl Row for Category with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    ballrooms: r[1].int(),
    cost_override: r[2].money(),
    created_at: r[3].text().unwrap_or(""),
    day: r[4].text(),
    duration: r[5].int(),
    locked: r[6].opt_bool(),
    max_heat_size: r[7].int(),
    name: r[8].text().unwrap_or(""),
    order: r[9].int(),
    pro: r[10].bool(),
    routines: r[11].opt_bool(),
    split: r[12].text(),
    studio_cost_override: r[13].money(),
    time: r[14].text(),
    updated_at: r[15].text().unwrap_or(""),
    use_category_scoring: r[16].bool(),
  }
}

///|
pub impl Row for Category with fn values(self) {
  [
    Integer(self.id),
    @db.opt_int(self.ballrooms),
    @db.opt_money(self.cost_override),
    @db.Text(self.created_at),
    @db.opt_text(self.day),
    @db.opt_int(self.duration),
    @db.opt_bool(self.locked),
    @db.opt_int(self.max_heat_size),
    @db.Text(self.name),
    @db.opt_int(self.order),
    @db.bool(self.pro),
    @db.opt_bool(self.routines),
    @db.opt_text(self.split),
    @db.opt_money(self.studio_cost_override),
    @db.opt_text(self.time),
    @db.Text(self.updated_at),
    @db.bool(self.use_category_scoring),
  ]
}

///|
/// A row of `dances`.
#derive(Eq, Debug)
pub(all) struct Dance {
  id : Int64
  closed_category_id : Int64?
  col : Int64?
  cost_override : @db.Money?
  created_at : String
  heat_length : Int64?
  limit : Int64?
  multi_category_id : Int64?
  name : String
  open_category_id : Int64?
  order : Int64?
  pro_closed_category_id : Int64?
  pro_multi_category_id : Int64?
  pro_open_category_id : Int64?
  pro_solo_category_id : Int64?
  row : Int64?
  semi_finals : Bool
  solo_category_id : Int64?
  updated_at : String
}

///|
pub impl Row for Dance with fn table() {
  "dances"
}

///|
pub impl Row for Dance with fn columns() {
  [
    "id", "closed_category_id", "col", "cost_override", "created_at", "heat_length",
    "limit", "multi_category_id", "name", "open_category_id", "order", "pro_closed_category_id",
    "pro_multi_category_id", "pro_open_category_id", "pro_solo_category_id", "row",
    "semi_finals", "solo_category_id", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Dance with fn blank() {
  {
    id: 0,
    closed_category_id: None,
    col: None,
    cost_override: None,
    created_at: "",
    heat_length: None,
    limit: None,
    multi_category_id: None,
    name: "",
    open_category_id: None,
    order: None,
    pro_closed_category_id: None,
    pro_multi_category_id: None,
    pro_open_category_id: None,
    pro_solo_category_id: None,
    row: None,
    semi_finals: false,
    solo_category_id: None,
    updated_at: "",
  }
}

///|
pub impl Row for Dance with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    closed_category_id: r[1].int(),
    col: r[2].int(),
    cost_override: r[3].money(),
    created_at: r[4].text().unwrap_or(""),
    heat_length: r[5].int(),
    limit: r[6].int(),
    multi_category_id: r[7].int(),
    name: r[8].text().unwrap_or(""),
    open_category_id: r[9].int(),
    order: r[10].int(),
    pro_closed_category_id: r[11].int(),
    pro_multi_category_id: r[12].int(),
    pro_open_category_id: r[13].int(),
    pro_solo_category_id: r[14].int(),
    row: r[15].int(),
    semi_finals: r[16].bool(),
    solo_category_id: r[17].int(),
    updated_at: r[18].text().unwrap_or(""),
  }
}

///|
pub impl Row for Dance with fn values(self) {
  [
    Integer(self.id),
    @db.opt_int(self.closed_category_id),
    @db.opt_int(self.col),
    @db.opt_money(self.cost_override),
    @db.Text(self.created_at),
    @db.opt_int(self.heat_length),
    @db.opt_int(self.limit),
    @db.opt_int(self.multi_category_id),
    @db.Text(self.name),
    @db.opt_int(self.open_category_id),
    @db.opt_int(self.order),
    @db.opt_int(self.pro_closed_category_id),
    @db.opt_int(self.pro_multi_category_id),
    @db.opt_int(self.pro_open_category_id),
    @db.opt_int(self.pro_solo_category_id),
    @db.opt_int(self.row),
    @db.bool(self.semi_finals),
    @db.opt_int(self.solo_category_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `entries`.
#derive(Eq, Debug)
pub(all) struct Entry {
  id : Int64
  age_id : Int64
  created_at : String
  follow_id : Int64
  instructor_id : Int64?
  lead_id : Int64
  level_id : Int64
  studio_id : Int64?
  updated_at : String
}

///|
pub impl Row for Entry with fn table() {
  "entries"
}

///|
pub impl Row for Entry with fn columns() {
  [
    "id", "age_id", "created_at", "follow_id", "instructor_id", "lead_id", "level_id",
    "studio_id", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Entry with fn blank() {
  {
    id: 0,
    age_id: 0,
    created_at: "",
    follow_id: 0,
    instructor_id: None,
    lead_id: 0,
    level_id: 0,
    studio_id: None,
    updated_at: "",
  }
}

///|
pub impl Row for Entry with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    age_id: r[1].int().unwrap_or(0),
    created_at: r[2].text().unwrap_or(""),
    follow_id: r[3].int().unwrap_or(0),
    instructor_id: r[4].int(),
    lead_id: r[5].int().unwrap_or(0),
    level_id: r[6].int().unwrap_or(0),
    studio_id: r[7].int(),
    updated_at: r[8].text().unwrap_or(""),
  }
}

///|
pub impl Row for Entry with fn values(self) {
  [
    Integer(self.id),
    @db.Integer(self.age_id),
    @db.Text(self.created_at),
    @db.Integer(self.follow_id),
    @db.opt_int(self.instructor_id),
    @db.Integer(self.lead_id),
    @db.Integer(self.level_id),
    @db.opt_int(self.studio_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `events`.
#derive(Eq, Debug)
pub(all) struct Event {
  id : Int64
  agenda_based_entries : Bool
  assign_judges : Int64
  backnums : Bool
  ballrooms : Int64
  closed_scoring : String
  column_order : Int64
  counter_color : String
  created_at : String
  current_heat : Int64?
  dance_limit : Int64?
  date : String?
  email : String?
  finalist : String
  font_family : String
  font_size : String
  heat_cost : @db.Money?
  heat_length : Int64?
  heat_order : String
  heat_range_age : Int64?
  heat_range_cat : Int64?
  heat_range_level : Int64?
  include_closed : Bool
  include_open : Bool
  include_times : Bool
  independent_instructors : Bool
  intermix : Bool
  judge_comments : Bool
  judge_recordings : Bool
  location : String?
  locked : Bool
  max_heat_size : Int64?
  multi_cost : @db.Money?
  multi_scoring : String
  name : String
  open_scoring : String
  package_required : Bool
  partnerless_entries : Bool
  payment_due : String?
  print_studio_heats : Bool
  pro_am : String
  pro_heat_cost : @db.Money?
  pro_heats : Bool
  pro_multi_cost : @db.Money?
  pro_solo_cost : @db.Money?
  proam_studio_invoice : String
  solo_cost : @db.Money?
  solo_length : Int64?
  solo_level_id : Int64?
  solo_scoring : String
  strict_scoring : Bool
  student_judge_assignments : Bool
  student_package_description : String?
  studio_formation_cost : @db.Money?
  table_size : Int64?
  theme : String?
  track_ages : Bool
  updated_at : String
}

///|
pub impl Row for Event with fn table() {
  "events"
}

///|
pub impl Row for Event with fn columns() {
  [
    "id", "agenda_based_entries", "assign_judges", "backnums", "ballrooms", "closed_scoring",
    "column_order", "counter_color", "created_at", "current_heat", "dance_limit",
    "date", "email", "finalist", "font_family", "font_size", "heat_cost", "heat_length",
    "heat_order", "heat_range_age", "heat_range_cat", "heat_range_level", "include_closed",
    "include_open", "include_times", "independent_instructors", "intermix", "judge_comments",
    "judge_recordings", "location", "locked", "max_heat_size", "multi_cost", "multi_scoring",
    "name", "open_scoring", "package_required", "partnerless_entries", "payment_due",
    "print_studio_heats", "pro_am", "pro_heat_cost", "pro_heats", "pro_multi_cost",
    "pro_solo_cost", "proam_studio_invoice", "solo_cost", "solo_length", "solo_level_id",
    "solo_scoring", "strict_scoring", "student_judge_assignments", "student_package_description",
    "studio_formation_cost", "table_size", "theme", "track_ages", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Event with fn blank() {
  {
    id: 0,
    agenda_based_entries: false,
    assign_judges: 0,
    backnums: true,
    ballrooms: 1,
    closed_scoring: "G",
    column_order: 1,
    counter_color: "#FFFFFF",
    created_at: "",
    current_heat: None,
    dance_limit: None,
    date: None,
    email: None,
    finalist: "F",
    font_family: "Helvetica, Arial",
    font_size: "100%",
    heat_cost: None,
    heat_length: None,
    heat_order: "L",
    heat_range_age: None,
    heat_range_cat: None,
    heat_range_level: None,
    include_closed: true,
    include_open: true,
    include_times: true,
    independent_instructors: false,
    intermix: true,
    judge_comments: false,
    judge_recordings: false,
    location: None,
    locked: false,
    max_heat_size: None,
    multi_cost: None,
    multi_scoring: "1",
    name: "",
    open_scoring: "1",
    package_required: true,
    partnerless_entries: false,
    payment_due: None,
    print_studio_heats: false,
    pro_am: "G",
    pro_heat_cost: None,
    pro_heats: false,
    pro_multi_cost: None,
    pro_solo_cost: None,
    proam_studio_invoice: "A",
    solo_cost: None,
    solo_length: None,
    solo_level_id: None,
    solo_scoring: "1",
    strict_scoring: false,
    student_judge_assignments: false,
    student_package_description: None,
    studio_formation_cost: None,
    table_size: None,
    theme: None,
    track_ages: true,
    updated_at: "",
  }
}

///|
pub impl Row for Event with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    agenda_based_entries: r[1].bool(),
    assign_judges: r[2].int().unwrap_or(0),
    backnums: r[3].bool(),
    ballrooms: r[4].int().unwrap_or(1),
    closed_scoring: r[5].text().unwrap_or("G"),
    column_order: r[6].int().unwrap_or(1),
    counter_color: r[7].text().unwrap_or("#FFFFFF"),
    created_at: r[8].text().unwrap_or(""),
    current_heat: r[9].int(),
    dance_limit: r[10].int(),
    date: r[11].text(),
    email: r[12].text(),
    finalist: r[13].text().unwrap_or("F"),
    font_family: r[14].text().unwrap_or("Helvetica, Arial"),
    font_size: r[15].text().unwrap_or("100%"),
    heat_cost: r[16].money(),
    heat_length: r[17].int(),
    heat_order: r[18].text().unwrap_or("L"),
    heat_range_age: r[19].int(),
    heat_range_cat: r[20].int(),
    heat_range_level: r[21].int(),
    include_closed: r[22].bool(),
    include_open: r[23].bool(),
    include_times: r[24].bool(),
    independent_instructors: r[25].bool(),
    intermix: r[26].bool(),
    judge_comments: r[27].bool(),
    judge_recordings: r[28].bool(),
    location: r[29].text(),
    locked: r[30].bool(),
    max_heat_size: r[31].int(),
    multi_cost: r[32].money(),
    multi_scoring: r[33].text().unwrap_or("1"),
    name: r[34].text().unwrap_or(""),
    open_scoring: r[35].text().unwrap_or("1"),
    package_required: r[36].bool(),
    partnerless_entries: r[37].bool(),
    payment_due: r[38].text(),
    print_studio_heats: r[39].bool(),
    pro_am: r[40].text().unwrap_or("G"),
    pro_heat_cost: r[41].money(),
    pro_heats: r[42].bool(),
    pro_multi_cost: r[43].money(),
    pro_solo_cost: r[44].money(),
    proam_studio_invoice: r[45].text().unwrap_or("A"),
    solo_cost: r[46].money(),
    solo_length: r[47].int(),
    solo_level_id: r[48].int(),
    solo_scoring: r[49].text().unwrap_or("1"),
    strict_scoring: r[50].bool(),
    student_judge_assignments: r[51].bool(),
    student_package_description: r[52].text(),
    studio_formation_cost: r[53].money(),
    table_size: r[54].int(),
    theme: r[55].text(),
    track_ages: r[56].bool(),
    updated_at: r[57].text().unwrap_or(""),
  }
}

///|
pub impl Row for Event with fn values(self) {
  [
    Integer(self.id),
    @db.bool(self.agenda_based_entries),
    @db.Integer(self.assign_judges),
    @db.bool(self.backnums),
    @db.Integer(self.ballrooms),
    @db.Text(self.closed_scoring),
    @db.Integer(self.column_order),
    @db.Text(self.counter_color),
    @db.Text(self.created_at),
    @db.opt_int(self.current_heat),
    @db.opt_int(self.dance_limit),
    @db.opt_text(self.date),
    @db.opt_text(self.email),
    @db.Text(self.finalist),
    @db.Text(self.font_family),
    @db.Text(self.font_size),
    @db.opt_money(self.heat_cost),
    @db.opt_int(self.heat_length),
    @db.Text(self.heat_order),
    @db.opt_int(self.heat_range_age),
    @db.opt_int(self.heat_range_cat),
    @db.opt_int(self.heat_range_level),
    @db.bool(self.include_closed),
    @db.bool(self.include_open),
    @db.bool(self.include_times),
    @db.bool(self.independent_instructors),
    @db.bool(self.intermix),
    @db.bool(self.judge_comments),
    @db.bool(self.judge_recordings),
    @db.opt_text(self.location),
    @db.bool(self.locked),
    @db.opt_int(self.max_heat_size),
    @db.opt_money(self.multi_cost),
    @db.Text(self.multi_scoring),
    @db.Text(self.name),
    @db.Text(self.open_scoring),
    @db.bool(self.package_required),
    @db.bool(self.partnerless_entries),
    @db.opt_text(self.payment_due),
    @db.bool(self.print_studio_heats),
    @db.Text(self.pro_am),
    @db.opt_money(self.pro_heat_cost),
    @db.bool(self.pro_heats),
    @db.opt_money(self.pro_multi_cost),
    @db.opt_money(self.pro_solo_cost),
    @db.Text(self.proam_studio_invoice),
    @db.opt_money(self.solo_cost),
    @db.opt_int(self.solo_length),
    @db.opt_int(self.solo_level_id),
    @db.Text(self.solo_scoring),
    @db.bool(self.strict_scoring),
    @db.bool(self.student_judge_assignments),
    @db.opt_text(self.student_package_description),
    @db.opt_money(self.studio_formation_cost),
    @db.opt_int(self.table_size),
    @db.opt_text(self.theme),
    @db.bool(self.track_ages),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `feedbacks`.
#derive(Eq, Debug)
pub(all) struct Feedback {
  id : Int64
  abbr : String?
  created_at : String
  order : Int64?
  updated_at : String
  value : String?
}

///|
pub impl Row for Feedback with fn table() {
  "feedbacks"
}

///|
pub impl Row for Feedback with fn columns() {
  ["id", "abbr", "created_at", "order", "updated_at", "value"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Feedback with fn blank() {
  {
    id: 0,
    abbr: None,
    created_at: "",
    order: None,
    updated_at: "",
    value: None,
  }
}

///|
pub impl Row for Feedback with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    abbr: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    order: r[3].int(),
    updated_at: r[4].text().unwrap_or(""),
    value: r[5].text(),
  }
}

///|
pub impl Row for Feedback with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.abbr),
    @db.Text(self.created_at),
    @db.opt_int(self.order),
    @db.Text(self.updated_at),
    @db.opt_text(self.value),
  ]
}

///|
/// A row of `formations`.
#derive(Eq, Debug)
pub(all) struct Formation {
  id : Int64
  created_at : String
  on_floor : Bool
  person_id : Int64
  solo_id : Int64
  updated_at : String
}

///|
pub impl Row for Formation with fn table() {
  "formations"
}

///|
pub impl Row for Formation with fn columns() {
  ["id", "created_at", "on_floor", "person_id", "solo_id", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Formation with fn blank() {
  {
    id: 0,
    created_at: "",
    on_floor: true,
    person_id: 0,
    solo_id: 0,
    updated_at: "",
  }
}

///|
pub impl Row for Formation with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    on_floor: r[2].bool(),
    person_id: r[3].int().unwrap_or(0),
    solo_id: r[4].int().unwrap_or(0),
    updated_at: r[5].text().unwrap_or(""),
  }
}

///|
pub impl Row for Formation with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.bool(self.on_floor),
    @db.Integer(self.person_id),
    @db.Integer(self.solo_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `heats`.
#derive(Eq, Debug)
pub(all) struct Heat {
  id : Int64
  ballroom : String?
  category : String?
  created_at : String
  dance_id : Int64
  entry_id : Int64
  number : Double?
  prev_number : Double?
  updated_at : String
}

///|
pub impl Row for Heat with fn table() {
  "heats"
}

///|
pub impl Row for Heat with fn columns() {
  [
    "id", "ballroom", "category", "created_at", "dance_id", "entry_id", "number",
    "prev_number", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Heat with fn blank() {
  {
    id: 0,
    ballroom: None,
    category: None,
    created_at: "",
    dance_id: 0,
    entry_id: 0,
    number: None,
    prev_number: None,
    updated_at: "",
  }
}

///|
pub impl Row for Heat with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    ballroom: r[1].text(),
    category: r[2].text(),
    created_at: r[3].text().unwrap_or(""),
    dance_id: r[4].int().unwrap_or(0),
    entry_id: r[5].int().unwrap_or(0),
    number: r[6].real(),
    prev_number: r[7].real(),
    updated_at: r[8].text().unwrap_or(""),
  }
}

///|
pub impl Row for Heat with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.ballroom),
    @db.opt_text(self.category),
    @db.Text(self.created_at),
    @db.Integer(self.dance_id),
    @db.Integer(self.entry_id),
    @db.opt_real(self.number),
    @db.opt_real(self.prev_number),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `judges`.
#derive(Eq, Debug)
pub(all) struct Judge {
  id : Int64
  ballroom : String
  created_at : String
  person_id : Int64
  present : Bool
  review_solos : String
  show_assignments : String
  sort : String?
  updated_at : String
}

///|
pub impl Row for Judge with fn table() {
  "judges"
}

///|
pub impl Row for Judge with fn columns() {
  [
    "id", "ballroom", "created_at", "person_id", "present", "review_solos", "show_assignments",
    "sort", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Judge with fn blank() {
  {
    id: 0,
    ballroom: "Both",
    created_at: "",
    person_id: 0,
    present: true,
    review_solos: "All",
    show_assignments: "first",
    sort: None,
    updated_at: "",
  }
}

///|
pub impl Row for Judge with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    ballroom: r[1].text().unwrap_or("Both"),
    created_at: r[2].text().unwrap_or(""),
    person_id: r[3].int().unwrap_or(0),
    present: r[4].bool(),
    review_solos: r[5].text().unwrap_or("All"),
    show_assignments: r[6].text().unwrap_or("first"),
    sort: r[7].text(),
    updated_at: r[8].text().unwrap_or(""),
  }
}

///|
pub impl Row for Judge with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.ballroom),
    @db.Text(self.created_at),
    @db.Integer(self.person_id),
    @db.bool(self.present),
    @db.Text(self.review_solos),
    @db.Text(self.show_assignments),
    @db.opt_text(self.sort),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `levels`.
#derive(Eq, Debug)
pub(all) struct Level {
  id : Int64
  created_at : String
  name : String
  updated_at : String
}

///|
pub impl Row for Level with fn table() {
  "levels"
}

///|
pub impl Row for Level with fn columns() {
  ["id", "created_at", "name", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Level with fn blank() {
  { id: 0, created_at: "", name: "", updated_at: "", }
}

///|
pub impl Row for Level with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    name: r[2].text().unwrap_or(""),
    updated_at: r[3].text().unwrap_or(""),
  }
}

///|
pub impl Row for Level with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.Text(self.name),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `locations`.
#derive(Eq, Debug)
pub(all) struct Location {
  id : Int64
  created_at : String
  key : String?
  latitude : Double?
  locale : String
  logo : String?
  longitude : Double?
  name : String
  region : String?
  sisters : String?
  trust_level : Int64
  updated_at : String
  user_id : Int64?
}

///|
pub impl Row for Location with fn table() {
  "locations"
}

///|
pub impl Row for Location with fn columns() {
  [
    "id", "created_at", "key", "latitude", "locale", "logo", "longitude", "name",
    "region", "sisters", "trust_level", "updated_at", "user_id",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Location with fn blank() {
  {
    id: 0,
    created_at: "",
    key: None,
    latitude: None,
    locale: "en_US",
    logo: None,
    longitude: None,
    name: "",
    region: None,
    sisters: None,
    trust_level: 0,
    updated_at: "",
    user_id: None,
  }
}

///|
pub impl Row for Location with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    key: r[2].text(),
    latitude: r[3].real(),
    locale: r[4].text().unwrap_or("en_US"),
    logo: r[5].text(),
    longitude: r[6].real(),
    name: r[7].text().unwrap_or(""),
    region: r[8].text(),
    sisters: r[9].text(),
    trust_level: r[10].int().unwrap_or(0),
    updated_at: r[11].text().unwrap_or(""),
    user_id: r[12].int(),
  }
}

///|
pub impl Row for Location with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.opt_text(self.key),
    @db.opt_real(self.latitude),
    @db.Text(self.locale),
    @db.opt_text(self.logo),
    @db.opt_real(self.longitude),
    @db.Text(self.name),
    @db.opt_text(self.region),
    @db.opt_text(self.sisters),
    @db.Integer(self.trust_level),
    @db.Text(self.updated_at),
    @db.opt_int(self.user_id),
  ]
}

///|
/// A row of `multi_levels`.
#derive(Eq, Debug)
pub(all) struct MultiLevel {
  id : Int64
  couple_type : String?
  created_at : String
  dance_id : Int64
  name : String
  start_age : Int64?
  start_level : Int64?
  stop_age : Int64?
  stop_level : Int64?
  updated_at : String
}

///|
pub impl Row for MultiLevel with fn table() {
  "multi_levels"
}

///|
pub impl Row for MultiLevel with fn columns() {
  [
    "id", "couple_type", "created_at", "dance_id", "name", "start_age", "start_level",
    "stop_age", "stop_level", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for MultiLevel with fn blank() {
  {
    id: 0,
    couple_type: None,
    created_at: "",
    dance_id: 0,
    name: "",
    start_age: None,
    start_level: None,
    stop_age: None,
    stop_level: None,
    updated_at: "",
  }
}

///|
pub impl Row for MultiLevel with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    couple_type: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    dance_id: r[3].int().unwrap_or(0),
    name: r[4].text().unwrap_or(""),
    start_age: r[5].int(),
    start_level: r[6].int(),
    stop_age: r[7].int(),
    stop_level: r[8].int(),
    updated_at: r[9].text().unwrap_or(""),
  }
}

///|
pub impl Row for MultiLevel with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.couple_type),
    @db.Text(self.created_at),
    @db.Integer(self.dance_id),
    @db.Text(self.name),
    @db.opt_int(self.start_age),
    @db.opt_int(self.start_level),
    @db.opt_int(self.stop_age),
    @db.opt_int(self.stop_level),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `multis`.
#derive(Eq, Debug)
pub(all) struct Multi {
  id : Int64
  created_at : String
  dance_id : Int64
  parent_id : Int64
  slot : Int64?
  updated_at : String
}

///|
pub impl Row for Multi with fn table() {
  "multis"
}

///|
pub impl Row for Multi with fn columns() {
  ["id", "created_at", "dance_id", "parent_id", "slot", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Multi with fn blank() {
  {
    id: 0,
    created_at: "",
    dance_id: 0,
    parent_id: 0,
    slot: None,
    updated_at: "",
  }
}

///|
pub impl Row for Multi with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    dance_id: r[2].int().unwrap_or(0),
    parent_id: r[3].int().unwrap_or(0),
    slot: r[4].int(),
    updated_at: r[5].text().unwrap_or(""),
  }
}

///|
pub impl Row for Multi with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.Integer(self.dance_id),
    @db.Integer(self.parent_id),
    @db.opt_int(self.slot),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `package_includes`.
#derive(Eq, Debug)
pub(all) struct PackageInclude {
  id : Int64
  created_at : String
  option_id : Int64
  package_id : Int64
  updated_at : String
}

///|
pub impl Row for PackageInclude with fn table() {
  "package_includes"
}

///|
pub impl Row for PackageInclude with fn columns() {
  ["id", "created_at", "option_id", "package_id", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for PackageInclude with fn blank() {
  { id: 0, created_at: "", option_id: 0, package_id: 0, updated_at: "", }
}

///|
pub impl Row for PackageInclude with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    option_id: r[2].int().unwrap_or(0),
    package_id: r[3].int().unwrap_or(0),
    updated_at: r[4].text().unwrap_or(""),
  }
}

///|
pub impl Row for PackageInclude with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.Integer(self.option_id),
    @db.Integer(self.package_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `payments`.
#derive(Eq, Debug)
pub(all) struct Payment {
  id : Int64
  amount : @db.Money?
  comment : String?
  created_at : String
  date : String?
  person_id : Int64
  updated_at : String
}

///|
pub impl Row for Payment with fn table() {
  "payments"
}

///|
pub impl Row for Payment with fn columns() {
  ["id", "amount", "comment", "created_at", "date", "person_id", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Payment with fn blank() {
  {
    id: 0,
    amount: None,
    comment: None,
    created_at: "",
    date: None,
    person_id: 0,
    updated_at: "",
  }
}

///|
pub impl Row for Payment with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    amount: r[1].money(),
    comment: r[2].text(),
    created_at: r[3].text().unwrap_or(""),
    date: r[4].text(),
    person_id: r[5].int().unwrap_or(0),
    updated_at: r[6].text().unwrap_or(""),
  }
}

///|
pub impl Row for Payment with fn values(self) {
  [
    Integer(self.id),
    @db.opt_money(self.amount),
    @db.opt_text(self.comment),
    @db.Text(self.created_at),
    @db.opt_text(self.date),
    @db.Integer(self.person_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `people`.
#derive(Eq, Debug)
pub(all) struct Person {
  id : Int64
  age_id : Int64?
  available : String?
  back : Int64?
  created_at : String
  exclude_id : Int64?
  independent : Bool
  invoice_to_id : Int64?
  level_id : Int64?
  name : String
  package_id : Int64?
  role : String?
  studio_id : Int64?
  table_id : Int64?
  type_ : String?
  updated_at : String
}

///|
pub impl Row for Person with fn table() {
  "people"
}

///|
pub impl Row for Person with fn columns() {
  [
    "id", "age_id", "available", "back", "created_at", "exclude_id", "independent",
    "invoice_to_id", "level_id", "name", "package_id", "role", "studio_id", "table_id",
    "type", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Person with fn blank() {
  {
    id: 0,
    age_id: None,
    available: None,
    back: None,
    created_at: "",
    exclude_id: None,
    independent: false,
    invoice_to_id: None,
    level_id: None,
    name: "",
    package_id: None,
    role: None,
    studio_id: None,
    table_id: None,
    type_: None,
    updated_at: "",
  }
}

///|
pub impl Row for Person with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    age_id: r[1].int(),
    available: r[2].text(),
    back: r[3].int(),
    created_at: r[4].text().unwrap_or(""),
    exclude_id: r[5].int(),
    independent: r[6].bool(),
    invoice_to_id: r[7].int(),
    level_id: r[8].int(),
    name: r[9].text().unwrap_or(""),
    package_id: r[10].int(),
    role: r[11].text(),
    studio_id: r[12].int(),
    table_id: r[13].int(),
    type_: r[14].text(),
    updated_at: r[15].text().unwrap_or(""),
  }
}

///|
pub impl Row for Person with fn values(self) {
  [
    Integer(self.id),
    @db.opt_int(self.age_id),
    @db.opt_text(self.available),
    @db.opt_int(self.back),
    @db.Text(self.created_at),
    @db.opt_int(self.exclude_id),
    @db.bool(self.independent),
    @db.opt_int(self.invoice_to_id),
    @db.opt_int(self.level_id),
    @db.Text(self.name),
    @db.opt_int(self.package_id),
    @db.opt_text(self.role),
    @db.opt_int(self.studio_id),
    @db.opt_int(self.table_id),
    @db.opt_text(self.type_),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `person_options`.
#derive(Eq, Debug)
pub(all) struct PersonOption {
  id : Int64
  created_at : String
  option_id : Int64
  person_id : Int64
  table_id : Int64?
  updated_at : String
}

///|
pub impl Row for PersonOption with fn table() {
  "person_options"
}

///|
pub impl Row for PersonOption with fn columns() {
  ["id", "created_at", "option_id", "person_id", "table_id", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for PersonOption with fn blank() {
  {
    id: 0,
    created_at: "",
    option_id: 0,
    person_id: 0,
    table_id: None,
    updated_at: "",
  }
}

///|
pub impl Row for PersonOption with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    option_id: r[2].int().unwrap_or(0),
    person_id: r[3].int().unwrap_or(0),
    table_id: r[4].int(),
    updated_at: r[5].text().unwrap_or(""),
  }
}

///|
pub impl Row for PersonOption with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.Integer(self.option_id),
    @db.Integer(self.person_id),
    @db.opt_int(self.table_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `questions`.
#derive(Eq, Debug)
pub(all) struct Question {
  id : Int64
  billable_id : Int64
  choices : String?
  created_at : String
  order : Int64?
  question_text : String
  question_type : String
  updated_at : String
}

///|
pub impl Row for Question with fn table() {
  "questions"
}

///|
pub impl Row for Question with fn columns() {
  [
    "id", "billable_id", "choices", "created_at", "order", "question_text", "question_type",
    "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Question with fn blank() {
  {
    id: 0,
    billable_id: 0,
    choices: None,
    created_at: "",
    order: None,
    question_text: "",
    question_type: "",
    updated_at: "",
  }
}

///|
pub impl Row for Question with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    billable_id: r[1].int().unwrap_or(0),
    choices: r[2].text(),
    created_at: r[3].text().unwrap_or(""),
    order: r[4].int(),
    question_text: r[5].text().unwrap_or(""),
    question_type: r[6].text().unwrap_or(""),
    updated_at: r[7].text().unwrap_or(""),
  }
}

///|
pub impl Row for Question with fn values(self) {
  [
    Integer(self.id),
    @db.Integer(self.billable_id),
    @db.opt_text(self.choices),
    @db.Text(self.created_at),
    @db.opt_int(self.order),
    @db.Text(self.question_text),
    @db.Text(self.question_type),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `recordings`.
#derive(Eq, Debug)
pub(all) struct Recording {
  id : Int64
  created_at : String
  heat_id : Int64
  judge_id : Int64
  updated_at : String
}

///|
pub impl Row for Recording with fn table() {
  "recordings"
}

///|
pub impl Row for Recording with fn columns() {
  ["id", "created_at", "heat_id", "judge_id", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Recording with fn blank() {
  { id: 0, created_at: "", heat_id: 0, judge_id: 0, updated_at: "", }
}

///|
pub impl Row for Recording with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    heat_id: r[2].int().unwrap_or(0),
    judge_id: r[3].int().unwrap_or(0),
    updated_at: r[4].text().unwrap_or(""),
  }
}

///|
pub impl Row for Recording with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.Integer(self.heat_id),
    @db.Integer(self.judge_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `regions`.
#derive(Eq, Debug)
pub(all) struct Region {
  id : Int64
  code : String?
  created_at : String
  latitude : Double?
  location : String?
  longitude : Double?
  type_ : String?
  updated_at : String
}

///|
pub impl Row for Region with fn table() {
  "regions"
}

///|
pub impl Row for Region with fn columns() {
  [
    "id", "code", "created_at", "latitude", "location", "longitude", "type", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Region with fn blank() {
  {
    id: 0,
    code: None,
    created_at: "",
    latitude: None,
    location: None,
    longitude: None,
    type_: None,
    updated_at: "",
  }
}

///|
pub impl Row for Region with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    code: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    latitude: r[3].real(),
    location: r[4].text(),
    longitude: r[5].real(),
    type_: r[6].text(),
    updated_at: r[7].text().unwrap_or(""),
  }
}

///|
pub impl Row for Region with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.code),
    @db.Text(self.created_at),
    @db.opt_real(self.latitude),
    @db.opt_text(self.location),
    @db.opt_real(self.longitude),
    @db.opt_text(self.type_),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `scores`.
#derive(Eq, Debug)
pub(all) struct Score {
  id : Int64
  bad : String?
  comments : String?
  created_at : String
  good : String?
  heat_id : Int64?
  judge_id : Int64
  person_id : Int64?
  slot : Int64?
  updated_at : String
  value : String?
}

///|
pub impl Row for Score with fn table() {
  "scores"
}

///|
pub impl Row for Score with fn columns() {
  [
    "id", "bad", "comments", "created_at", "good", "heat_id", "judge_id", "person_id",
    "slot", "updated_at", "value",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Score with fn blank() {
  {
    id: 0,
    bad: None,
    comments: None,
    created_at: "",
    good: None,
    heat_id: None,
    judge_id: 0,
    person_id: None,
    slot: None,
    updated_at: "",
    value: None,
  }
}

///|
pub impl Row for Score with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    bad: r[1].text(),
    comments: r[2].text(),
    created_at: r[3].text().unwrap_or(""),
    good: r[4].text(),
    heat_id: r[5].int(),
    judge_id: r[6].int().unwrap_or(0),
    person_id: r[7].int(),
    slot: r[8].int(),
    updated_at: r[9].text().unwrap_or(""),
    value: r[10].text(),
  }
}

///|
pub impl Row for Score with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.bad),
    @db.opt_text(self.comments),
    @db.Text(self.created_at),
    @db.opt_text(self.good),
    @db.opt_int(self.heat_id),
    @db.Integer(self.judge_id),
    @db.opt_int(self.person_id),
    @db.opt_int(self.slot),
    @db.Text(self.updated_at),
    @db.opt_text(self.value),
  ]
}

///|
/// A row of `showcases`.
#derive(Eq, Debug)
pub(all) struct Showca {
  id : Int64
  created_at : String
  date : String?
  key : String?
  location_id : Int64
  name : String
  order : Int64?
  updated_at : String
  year : Int64?
}

///|
pub impl Row for Showca with fn table() {
  "showcases"
}

///|
pub impl Row for Showca with fn columns() {
  [
    "id", "created_at", "date", "key", "location_id", "name", "order", "updated_at",
    "year",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Showca with fn blank() {
  {
    id: 0,
    created_at: "",
    date: None,
    key: None,
    location_id: 0,
    name: "",
    order: None,
    updated_at: "",
    year: None,
  }
}

///|
pub impl Row for Showca with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    date: r[2].text(),
    key: r[3].text(),
    location_id: r[4].int().unwrap_or(0),
    name: r[5].text().unwrap_or(""),
    order: r[6].int(),
    updated_at: r[7].text().unwrap_or(""),
    year: r[8].int(),
  }
}

///|
pub impl Row for Showca with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.opt_text(self.date),
    @db.opt_text(self.key),
    @db.Integer(self.location_id),
    @db.Text(self.name),
    @db.opt_int(self.order),
    @db.Text(self.updated_at),
    @db.opt_int(self.year),
  ]
}

///|
/// A row of `solos`.
#derive(Eq, Debug)
pub(all) struct Solo {
  id : Int64
  artist : String?
  category_override_id : Int64?
  combo_dance_id : Int64?
  created_at : String
  heat_id : Int64
  order : Int64?
  song : String?
  updated_at : String
}

///|
pub impl Row for Solo with fn table() {
  "solos"
}

///|
pub impl Row for Solo with fn columns() {
  [
    "id", "artist", "category_override_id", "combo_dance_id", "created_at", "heat_id",
    "order", "song", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Solo with fn blank() {
  {
    id: 0,
    artist: None,
    category_override_id: None,
    combo_dance_id: None,
    created_at: "",
    heat_id: 0,
    order: None,
    song: None,
    updated_at: "",
  }
}

///|
pub impl Row for Solo with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    artist: r[1].text(),
    category_override_id: r[2].int(),
    combo_dance_id: r[3].int(),
    created_at: r[4].text().unwrap_or(""),
    heat_id: r[5].int().unwrap_or(0),
    order: r[6].int(),
    song: r[7].text(),
    updated_at: r[8].text().unwrap_or(""),
  }
}

///|
pub impl Row for Solo with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.artist),
    @db.opt_int(self.category_override_id),
    @db.opt_int(self.combo_dance_id),
    @db.Text(self.created_at),
    @db.Integer(self.heat_id),
    @db.opt_int(self.order),
    @db.opt_text(self.song),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `songs`.
#derive(Eq, Debug)
pub(all) struct Song {
  id : Int64
  artist : String?
  created_at : String
  dance_id : Int64
  order : Int64?
  title : String?
  updated_at : String
}

///|
pub impl Row for Song with fn table() {
  "songs"
}

///|
pub impl Row for Song with fn columns() {
  ["id", "artist", "created_at", "dance_id", "order", "title", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Song with fn blank() {
  {
    id: 0,
    artist: None,
    created_at: "",
    dance_id: 0,
    order: None,
    title: None,
    updated_at: "",
  }
}

///|
pub impl Row for Song with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    artist: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    dance_id: r[3].int().unwrap_or(0),
    order: r[4].int(),
    title: r[5].text(),
    updated_at: r[6].text().unwrap_or(""),
  }
}

///|
pub impl Row for Song with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.artist),
    @db.Text(self.created_at),
    @db.Integer(self.dance_id),
    @db.opt_int(self.order),
    @db.opt_text(self.title),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `studio_pairs`.
#derive(Eq, Debug)
pub(all) struct StudioPair {
  id : Int64
  created_at : String
  studio1_id : Int64
  studio2_id : Int64
  updated_at : String
}

///|
pub impl Row for StudioPair with fn table() {
  "studio_pairs"
}

///|
pub impl Row for StudioPair with fn columns() {
  ["id", "created_at", "studio1_id", "studio2_id", "updated_at"]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for StudioPair with fn blank() {
  { id: 0, created_at: "", studio1_id: 0, studio2_id: 0, updated_at: "", }
}

///|
pub impl Row for StudioPair with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    studio1_id: r[2].int().unwrap_or(0),
    studio2_id: r[3].int().unwrap_or(0),
    updated_at: r[4].text().unwrap_or(""),
  }
}

///|
pub impl Row for StudioPair with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.Integer(self.studio1_id),
    @db.Integer(self.studio2_id),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `studios`.
#derive(Eq, Debug)
pub(all) struct Studio {
  id : Int64
  ballroom : String?
  created_at : String
  default_guest_package_id : Int64?
  default_professional_package_id : Int64?
  default_student_package_id : Int64?
  email : String?
  heat_cost : @db.Money?
  multi_cost : @db.Money?
  name : String
  solo_cost : @db.Money?
  student_heat_cost : @db.Money?
  student_multi_cost : @db.Money?
  student_registration_cost : @db.Money?
  student_solo_cost : @db.Money?
  tables : Int64?
  updated_at : String
}

///|
pub impl Row for Studio with fn table() {
  "studios"
}

///|
pub impl Row for Studio with fn columns() {
  [
    "id", "ballroom", "created_at", "default_guest_package_id", "default_professional_package_id",
    "default_student_package_id", "email", "heat_cost", "multi_cost", "name", "solo_cost",
    "student_heat_cost", "student_multi_cost", "student_registration_cost", "student_solo_cost",
    "tables", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Studio with fn blank() {
  {
    id: 0,
    ballroom: None,
    created_at: "",
    default_guest_package_id: None,
    default_professional_package_id: None,
    default_student_package_id: None,
    email: None,
    heat_cost: None,
    multi_cost: None,
    name: "",
    solo_cost: None,
    student_heat_cost: None,
    student_multi_cost: None,
    student_registration_cost: None,
    student_solo_cost: None,
    tables: None,
    updated_at: "",
  }
}

///|
pub impl Row for Studio with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    ballroom: r[1].text(),
    created_at: r[2].text().unwrap_or(""),
    default_guest_package_id: r[3].int(),
    default_professional_package_id: r[4].int(),
    default_student_package_id: r[5].int(),
    email: r[6].text(),
    heat_cost: r[7].money(),
    multi_cost: r[8].money(),
    name: r[9].text().unwrap_or(""),
    solo_cost: r[10].money(),
    student_heat_cost: r[11].money(),
    student_multi_cost: r[12].money(),
    student_registration_cost: r[13].money(),
    student_solo_cost: r[14].money(),
    tables: r[15].int(),
    updated_at: r[16].text().unwrap_or(""),
  }
}

///|
pub impl Row for Studio with fn values(self) {
  [
    Integer(self.id),
    @db.opt_text(self.ballroom),
    @db.Text(self.created_at),
    @db.opt_int(self.default_guest_package_id),
    @db.opt_int(self.default_professional_package_id),
    @db.opt_int(self.default_student_package_id),
    @db.opt_text(self.email),
    @db.opt_money(self.heat_cost),
    @db.opt_money(self.multi_cost),
    @db.Text(self.name),
    @db.opt_money(self.solo_cost),
    @db.opt_money(self.student_heat_cost),
    @db.opt_money(self.student_multi_cost),
    @db.opt_money(self.student_registration_cost),
    @db.opt_money(self.student_solo_cost),
    @db.opt_int(self.tables),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `tables`.
#derive(Eq, Debug)
pub(all) struct Table {
  id : Int64
  col : Int64?
  created_at : String
  locked : Bool
  number : Int64?
  option_id : Int64?
  row : Int64?
  size : Int64?
  updated_at : String
}

///|
pub impl Row for Table with fn table() {
  "tables"
}

///|
pub impl Row for Table with fn columns() {
  [
    "id", "col", "created_at", "locked", "number", "option_id", "row", "size", "updated_at",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for Table with fn blank() {
  {
    id: 0,
    col: None,
    created_at: "",
    locked: false,
    number: None,
    option_id: None,
    row: None,
    size: None,
    updated_at: "",
  }
}

///|
pub impl Row for Table with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    col: r[1].int(),
    created_at: r[2].text().unwrap_or(""),
    locked: r[3].bool(),
    number: r[4].int(),
    option_id: r[5].int(),
    row: r[6].int(),
    size: r[7].int(),
    updated_at: r[8].text().unwrap_or(""),
  }
}

///|
pub impl Row for Table with fn values(self) {
  [
    Integer(self.id),
    @db.opt_int(self.col),
    @db.Text(self.created_at),
    @db.bool(self.locked),
    @db.opt_int(self.number),
    @db.opt_int(self.option_id),
    @db.opt_int(self.row),
    @db.opt_int(self.size),
    @db.Text(self.updated_at),
  ]
}

///|
/// A row of `users`.
#derive(Eq, Debug)
pub(all) struct User {
  id : Int64
  created_at : String
  email : String?
  link : String?
  name1 : String?
  name2 : String?
  password : String?
  sites : String?
  token : String?
  updated_at : String
  userid : String?
}

///|
pub impl Row for User with fn table() {
  "users"
}

///|
pub impl Row for User with fn columns() {
  [
    "id", "created_at", "email", "link", "name1", "name2", "password", "sites", "token",
    "updated_at", "userid",
  ]
}

///|
/// A new one, not saved: the defaults, and no id.
pub impl Row for User with fn blank() {
  {
    id: 0,
    created_at: "",
    email: None,
    link: None,
    name1: None,
    name2: None,
    password: None,
    sites: None,
    token: None,
    updated_at: "",
    userid: None,
  }
}

///|
pub impl Row for User with fn read(r) {
  {
    id: r[0].int().unwrap_or(0),
    created_at: r[1].text().unwrap_or(""),
    email: r[2].text(),
    link: r[3].text(),
    name1: r[4].text(),
    name2: r[5].text(),
    password: r[6].text(),
    sites: r[7].text(),
    token: r[8].text(),
    updated_at: r[9].text().unwrap_or(""),
    userid: r[10].text(),
  }
}

///|
pub impl Row for User with fn values(self) {
  [
    Integer(self.id),
    @db.Text(self.created_at),
    @db.opt_text(self.email),
    @db.opt_text(self.link),
    @db.opt_text(self.name1),
    @db.opt_text(self.name2),
    @db.opt_text(self.password),
    @db.opt_text(self.sites),
    @db.opt_text(self.token),
    @db.Text(self.updated_at),
    @db.opt_text(self.userid),
  ]
}
