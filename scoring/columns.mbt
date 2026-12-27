///|
/// The tables the judges' pages read, each with the columns they read, as in showcase's
/// OfflineController. Nothing else leaves the server: no payments, contact details or prices. A
/// column added to the schema stays there until it's named here.
let shared : Array[(String, Array[String])] = [
  (
    "active_storage_attachments",
    ["id", "blob_id", "created_at", "name", "record_id", "record_type"],
  ),
  (
    "active_storage_blobs",
    [
      "id", "byte_size", "content_type", "created_at", "filename", "key", "service_name",
    ],
  ),
  ("ages", ["id", "category", "created_at", "updated_at"]),
  (
    "cat_extensions",
    [
      "id", "category_id", "created_at", "day", "duration", "order", "part", "start_heat",
      "time", "updated_at",
    ],
  ),
  (
    "categories",
    [
      "id", "ballrooms", "created_at", "day", "duration", "max_heat_size", "name",
      "order", "pro", "split", "time", "updated_at", "use_category_scoring",
    ],
  ),
  (
    "dances",
    [
      "id", "closed_category_id", "col", "created_at", "heat_length", "multi_category_id",
      "name", "open_category_id", "order", "pro_closed_category_id", "pro_multi_category_id",
      "pro_open_category_id", "pro_solo_category_id", "row", "semi_finals", "solo_category_id",
      "updated_at",
    ],
  ),
  (
    "entries",
    [
      "id", "age_id", "created_at", "follow_id", "instructor_id", "lead_id", "level_id",
      "studio_id", "updated_at",
    ],
  ),
  (
    "events",
    [
      "id", "assign_judges", "backnums", "ballrooms", "closed_scoring", "column_order",
      "counter_color", "created_at", "current_heat", "date", "heat_length", "heat_range_cat",
      "judge_comments", "location", "max_heat_size", "multi_scoring", "name", "open_scoring",
      "pro_am", "solo_length", "solo_scoring", "student_judge_assignments", "track_ages",
      "updated_at",
    ],
  ),
  ("feedbacks", ["id", "abbr", "created_at", "order", "updated_at", "value"]),
  (
    "formations",
    ["id", "created_at", "on_floor", "person_id", "solo_id", "updated_at"],
  ),
  (
    "heats",
    [
      "id", "ballroom", "category", "created_at", "dance_id", "entry_id", "number",
      "updated_at",
    ],
  ),
  (
    "judges",
    [
      "id", "ballroom", "created_at", "person_id", "present", "review_solos", "show_assignments",
      "sort", "updated_at",
    ],
  ),
  ("levels", ["id", "created_at", "name", "updated_at"]),
  ("multi_levels", ["id", "created_at", "dance_id", "name", "updated_at"]),
  (
    "multis",
    ["id", "created_at", "dance_id", "parent_id", "slot", "updated_at"],
  ),
  (
    "people",
    [
      "id", "age_id", "back", "created_at", "level_id", "name", "studio_id", "type",
      "updated_at",
    ],
  ),
  (
    "scores",
    [
      "id", "bad", "comments", "created_at", "good", "heat_id", "judge_id", "person_id",
      "slot", "updated_at", "value",
    ],
  ),
  (
    "solos",
    [
      "id", "artist", "category_override_id", "combo_dance_id", "created_at", "heat_id",
      "order", "song", "updated_at",
    ],
  ),
  (
    "songs",
    ["id", "artist", "created_at", "dance_id", "order", "title", "updated_at"],
  ),
  ("studios", ["id", "ballroom", "created_at", "name", "tables", "updated_at"]),
]
