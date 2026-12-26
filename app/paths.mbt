///|
/// showcase's paths, by the names its route helpers have. Those served by areas not ported yet
/// lead to Rails.
fn Site::studios_path(self : Site) -> String {
  "\{self.root}/studios"
}

///|
fn Site::new_studio_path(self : Site) -> String {
  "\{self.root}/studios/new"
}

///|
fn Site::studio_path(self : Site, id : Int64) -> String {
  "\{self.root}/studios/\{id}"
}

///|
fn Site::edit_studio_path(self : Site, id : Int64) -> String {
  "\{self.root}/studios/\{id}/edit"
}

///|
fn Site::unpair_studio_path(self : Site, id : Int64) -> String {
  "\{self.root}/studios/\{id}/unpair"
}

///|
/// A printed page of a studio's: `heats`, `invoice`, `student-invoices` or `scores`.
fn Site::studio_pdf_path(self : Site, id : Int64, page : String) -> String {
  let size = match self.papersize {
    Some(p) => "?papersize=\{@web.percent(p)}"
    None => ""
  }
  "\{self.root}/studios/\{id}/\{page}.pdf\{size}"
}

///|
fn Site::solos_studio_path(self : Site, id : Int64) -> String {
  "\{self.root}/studios/\{id}/solos"
}

///|
fn Site::person_path(self : Site, id : Int64) -> String {
  "\{self.root}/people/\{id}"
}

///|
fn Site::new_person_path(self : Site, studio~ : Int64) -> String {
  "\{self.root}/people/new?studio=\{studio}"
}

///|
fn Site::new_formation_path(self : Site, studio~ : Int64) -> String {
  "\{self.root}/formations/new?studio=\{studio}"
}

///|
fn Site::tables_path(self : Site) -> String {
  "\{self.root}/tables"
}

///|
fn Site::studio_tables_path(self : Site, id : Int64) -> String {
  "\{self.root}/tables/studio/\{id}"
}

///|
fn Site::home_path(self : Site) -> String {
  "\{self.root}/"
}

///|
/// Rails' `root_path`, which has no slash after a scope.
fn Site::root_path(self : Site) -> String {
  if self.root == "" {
    "/"
  } else {
    self.root
  }
}
