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
  self.pdf_path("/studios/\{id}/\{page}", tagged=true, typst=true)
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
fn Site::tables_path(self : Site, option~ : @rows.Billable? = None) -> String {
  "\{self.root}/tables\{of_option(option)}"
}

///|
/// The part of a path that says which option's tables it's for.
fn of_option(option : @rows.Billable?) -> String {
  query_text([("option_id", option.map(o => o.id.to_string()))])
}

///|
/// A page about an option's tables, or the main ones: `new`, `arrange`, `assign` and so on.
fn Site::tables_page_path(
  self : Site,
  page : String,
  option : @rows.Billable?,
) -> String {
  "\{self.root}/tables/\{page}\{of_option(option)}"
}

///|
fn Site::arrange_tables_path(self : Site, option : @rows.Billable?) -> String {
  self.tables_page_path("arrange", option)
}

///|
fn Site::public_tables_path(self : Site, option : @rows.Billable?) -> String {
  "\{self.root}/public/tables\{of_option(option)}"
}

///|
fn Site::table_path(self : Site, id : Int64) -> String {
  "\{self.root}/tables/\{id}"
}

///|
fn Site::edit_table_path(
  self : Site,
  id : Int64,
  option~ : @rows.Billable? = None,
) -> String {
  "\{self.root}/tables/\{id}/edit\{of_option(option)}"
}

///|
fn Site::studio_tables_path(
  self : Site,
  id : Int64,
  option~ : @rows.Billable? = None,
) -> String {
  "\{self.root}/tables/studio/\{id}\{of_option(option)}"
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

///|
/// `?a=1&b=2` from those that are there, encoded as Rails does.
fn query_text(pairs : Array[(String, String?)]) -> String {
  let parts = pairs.filter_map(p => {
    p.1.map(v => "\{p.0}=\{@web.percent(v).replace_all(old="%20", new="+")}")
  })
  if parts.is_empty() {
    ""
  } else {
    "?\{parts.join("&")}"
  }
}

///|
fn Site::heatlist_path(
  self : Site,
  judge : Int64,
  style : String?,
  sort? : String,
) -> String {
  "\{self.root}/scores/\{judge}/heatlist\{query_text([("sort", sort), ("style", style)])}"
}

///|
fn Site::heatlist_qrcode_path(
  self : Site,
  judge : Int64,
  style : String?,
) -> String {
  "\{self.root}/scores/\{judge}/heatlist/qrcode\{query_text([("style", style)])}"
}

///|
fn Site::sort_scores_path(self : Site, judge : Int64) -> String {
  "\{self.root}/scores/\{judge}/sort"
}

///|
fn Site::show_assignments_path(self : Site, judge : Int64) -> String {
  // A judge's browser answers only what's under their own address.
  let whose = if self.offline { "scores" } else { "people" }
  "\{self.root}/\{whose}/\{judge}/show_assignments"
}

///|
fn Site::heat_path(
  self : Site,
  judge : Int64,
  number : Double,
  slot : Int64?,
  style : String?,
) -> String {
  let slot = slot.map(n => "/\{n}").unwrap_or("")
  "\{self.root}/scores/\{judge}/heat/\{number_text(number)}\{slot}\{query_text([("style", style)])}"
}

///|
fn Site::post_score_path(self : Site, judge : Int64) -> String {
  "\{self.root}/scores/\{judge}/post"
}

///|
fn Site::post_feedback_path(self : Site, judge : Int64) -> String {
  "\{self.root}/scores/\{judge}/post-feedback"
}

///|
fn Site::update_rank_path(self : Site, judge : Int64) -> String {
  "\{self.root}/scores/\{judge}/update-rank"
}

///|
fn Site::start_heat_path(self : Site) -> String {
  "\{self.root}/event/start_heat"
}

///|
fn Site::feedbacks_path(self : Site) -> String {
  "\{self.root}/feedbacks"
}

///|
fn Site::toggle_present_path(self : Site, id : Int64) -> String {
  "\{self.root}/people/\{id}/toggle_present"
}

///|
/// Where a judge scores a heat, or its first dance if it has several. In the `recordings` style,
/// where they record what they have to say.
fn Site::listed_heat_path(
  self : Site,
  list : Heatlist,
  heat : Placed,
) -> String {
  let slot = if heat.category == "Multi" { "/1" } else { "" }
  let at = "\{list.judge.id}/heat/\{number_text(heat.number)}\{slot}"
  if list.style == Some("recordings") {
    "\{self.root}/recordings/\{at}"
  } else {
    "\{self.root}/scores/\{at}\{query_text([("style", list.style)])}"
  }
}

///|
fn Site::callbacks_path(self : Site, details : Bool) -> String {
  "\{self.root}/scores/\{if details { "details/" } else { "" }}callbacks"
}

///|
/// A page of scores: the best, or everyone's.
fn Site::scores_path(self : Site, name : String, details : Bool) -> String {
  "\{self.root}/scores/\{if details { "details/" } else { "" }}\{name}"
}

///|
/// How a competition's places were worked out.
fn Site::skating_path(self : Site, dance : Int64) -> String {
  "\{self.root}/scores/skating/\{dance}"
}

///|
fn Site::multis_path(self : Site) -> String {
  "\{self.root}/scores/multis"
}

///|
fn Site::counter_art_path(self : Site, art : Art) -> String {
  "\{self.root}/public/counter-art/\{art.key}"
}

///|
/// `/people`, or a list under it such as `couples`.
fn Site::people_path(self : Site, list? : String) -> String {
  "\{self.root}/people\{list.map(l => "/\{l}").unwrap_or("")}"
}

///|
fn Site::people_package_path(self : Site, id : Int64) -> String {
  "\{self.root}/people/package/\{id}"
}

///|
fn Site::remove_option_path(self : Site, id : Int64) -> String {
  "\{self.root}/people/\{id}/remove_option"
}

///|
fn Site::missing_billable_path(self : Site, id : Int64) -> String {
  "\{self.root}/billables/\{id}/missing"
}

///|
fn Site::backs_path(self : Site) -> String {
  self.people_path(list="backs")
}

///|
fn Site::couples_entries_path(self : Site) -> String {
  "\{self.root}/entries/couples"
}

///|
fn Site::edit_person_path(self : Site, id : Int64) -> String {
  "\{self.root}/people/\{id}/edit"
}

///|
/// The event's settings, open at its prices.
fn Site::prices_path(self : Site) -> String {
  "\{self.root}/event/settings?tab=Prices"
}

///|
fn Site::billables_path(self : Site) -> String {
  "\{self.root}/billables"
}

///|
fn Site::billable_path(self : Site, id : Int64) -> String {
  "\{self.billables_path()}/\{id}"
}

///|
/// The event's settings, open at its staff.
fn Site::staff_settings_path(self : Site) -> String {
  "\{self.root}/event/settings?tab=Staff"
}

///|
/// A page to print. `query`: by name, as Rails has them in order. `tagged`: with
/// the tags that screen readers use, for what's likely to be read on a screen.
/// `typst`: made by Typst, for what has a template in showcase's app/typst.
fn Site::pdf_path(
  self : Site,
  path : String,
  query~ : Array[(String, String?)] = [],
  tagged~ : Bool = false,
  typst~ : Bool = false,
) -> String {
  let flag = on => if on { Some("true") } else { None }
  let query = [
    ("papersize", self.papersize),
    ("tagged", flag(tagged)),
    ("typst", flag(typst)),
    ..query,
  ]
  query.sort_by((a, b) => a.0.lexical_compare(b.0))
  "\{self.root}\{path}.pdf\{query_text(query)}"
}

///|
/// Where to enter something new for someone: `entries`, `solos` or `formations`.
fn Site::new_for_path(
  self : Site,
  what : String,
  person : Int64,
  routine~ : Bool = false,
) -> String {
  "\{self.root}/\{what}/new?primary=\{person}\{if routine { "&routine=true" } else { "" }}"
}

///|
/// Something to do with one person, such as `invoice` or `assign_judges`.
fn Site::person_do_path(self : Site, id : Int64, what : String) -> String {
  "\{self.root}/people/\{id}/\{what}"
}

///|
fn Site::payments_path(self : Site, person : Int64) -> String {
  self.person_do_path(person, "payments")
}

///|
fn Site::entries_path(self : Site) -> String {
  "\{self.root}/entries"
}

///|
fn Site::entry_path(self : Site, id : Int64) -> String {
  "\{self.root}/entries/\{id}"
}

///|
/// The agenda.
fn Site::categories_path(self : Site) -> String {
  "\{self.root}/categories"
}

///|
fn Site::dances_path(self : Site) -> String {
  "\{self.root}/dances"
}

///|
/// The page of every solo, or something to do with them all: `drop`, `sort_level` or `sort_gap`.
fn Site::solos_path(self : Site, what? : String) -> String {
  "\{self.root}/solos\{what.map(w => "/\{w}").unwrap_or("")}"
}

///|
fn Site::solo_path(self : Site, id : Int64) -> String {
  "\{self.root}/solos/\{id}"
}

///|
fn Site::solo_song_path(self : Site, id : Int64) -> String {
  "\{self.root}/solos/\{id}/song"
}

///|
/// The same, for a page that keeps songs by their address: another song has another.
fn Site::kept_song_path(self : Site, id : Int64, key : String) -> String {
  "\{self.root}/solos/\{id}/song/\{key}"
}

///|
/// One of a dance's songs, or something to do with it: `edit`, or the `file` itself.
fn Site::song_path(self : Site, id : Int64, what? : String) -> String {
  "\{self.root}/songs/\{id}\{what.map(w => "/\{w}").unwrap_or("")}"
}

///|
/// A dance's list of who's in it.
fn Site::dance_entries_path(self : Site, id : Int64) -> String {
  "\{self.root}/dances/\{id}/entries"
}

///|
/// The multi-dances. (`multis_path` is their results.)
fn Site::multi_dances_path(self : Site) -> String {
  "\{self.root}/multis"
}

///|
fn Site::multi_dance_path(self : Site, id : Int64) -> String {
  "\{self.root}/multis/\{id}"
}

///|
fn Site::edit_dance_path(self : Site, id : Int64) -> String {
  "\{self.root}/dances/\{id}/edit"
}

///|
/// The page that arranges the dances for the entry form.
fn Site::dances_form_path(self : Site) -> String {
  "\{self.root}/dances/form"
}

///|
fn Site::dance_path(self : Site, id : Int64) -> String {
  "\{self.root}/dances/\{id}"
}

///|
/// The agenda, by heat.
fn Site::heats_path(self : Site) -> String {
  "\{self.root}/heats"
}

///|
/// A section of the agenda, at something in it.
fn Site::section_path(self : Site, slug : String, at : String) -> String {
  "\{self.heats_path()}?cat=\{slug}#\{at}"
}

///|
fn Site::category_path(self : Site, id : Int64) -> String {
  "\{self.root}/categories/\{id}/edit"
}

///|
fn Site::dance_songs_path(self : Site, id : Int64) -> String {
  "\{self.root}/dances/\{id}/songs"
}

///|
fn Site::dance_agenda_path(self : Site) -> String {
  "\{self.root}/dances/agenda"
}

///|
/// A category's form, or that of a later part of one.
fn Site::edit_item_path(self : Site, item : Item) -> String {
  match item.extension {
    Some(part) => "\{self.category_path(part.id)}?part=\{part_text(part)}"
    None => self.category_path(item.category.id)
  }
}

///|
/// One of the pages of the event's settings.
fn Site::settings_path(self : Site, tab : String) -> String {
  "\{self.root}/event/settings?tab=\{@web.percent(tab)}"
}

///|
fn Site::event_path(self : Site, event : @rows.Event) -> String {
  "\{self.root}/event/\{event.id}"
}
