///|
/// How a language writes dates. Between the braces are the first and the last day of a range, with their
/// months and years, or the one day.
priv struct Dates {
  months : String
  weekdays : String
  one : String
  /// From one day to another: in one month, in one year, or from one year to another.
  month : String
  year : String
  years : String
  /// The first two when the event isn't this year, which is then said.
  month_and_year : String
  year_and_year : String
}

///|
/// For the locales that showcase has. Any other is written as in the United States.
fn dates_in(locale : String) -> Dates {
  match locale {
    "en_GB" | "en_CA" | "en_AU" =>
      {
        months: "January February March April May June July August September October November December",
        weekdays: "Sunday Monday Tuesday Wednesday Thursday Friday Saturday",
        one: "[weekday], [day] [month] [year]",
        month: "[sd]–[ed] [sm]",
        year: "[sd] [sm] – [ed] [em]",
        years: "[sd] [sm] [sy] – [ed] [em] [ey]",
        month_and_year: "[sd]–[ed] [sm] [sy]",
        year_and_year: "[sd] [sm] – [ed] [em] [sy]",
      }
    "fr_CA" | "fr_FR" =>
      {
        months: "janvier février mars avril mai juin juillet août septembre octobre novembre décembre",
        weekdays: "dimanche lundi mardi mercredi jeudi vendredi samedi",
        one: "[weekday] [day] [month] [year]",
        month: "[sd] au [ed] [sm]",
        year: "[sd] [sm] au [ed] [em]",
        years: "[sd] [sm] [sy] au [ed] [em] [ey]",
        month_and_year: "[sd] au [ed] [sm] [sy]",
        year_and_year: "[sd] [sm] au [ed] [em] [sy]",
      }
    "pl_PL" =>
      {
        months: "stycznia lutego marca kwietnia maja czerwca lipca sierpnia września października listopada grudnia",
        weekdays: "niedziela poniedziałek wtorek środa czwartek piątek sobota",
        one: "[weekday], [day] [month] [year]",
        month: "[sm] [sd]–[ed]",
        year: "[sm] [sd] – [em] [ed]",
        years: "[sm] [sd], [sy] – [em] [ed], [ey]",
        month_and_year: "[sm] [sd]–[ed], [sy]",
        year_and_year: "[sm] [sd] – [em] [ed], [sy]",
      }
    "de_DE" =>
      {
        months: "Januar Februar März April Mai Juni Juli August September Oktober November Dezember",
        weekdays: "Sonntag Montag Dienstag Mittwoch Donnerstag Freitag Samstag",
        one: "[weekday], [day]. [month] [year]",
        month: "[sd].–[ed]. [sm]",
        year: "[sd]. [sm] – [ed]. [em]",
        years: "[sd]. [sm] [sy] – [ed]. [em] [ey]",
        month_and_year: "[sd].–[ed]. [sm] [sy]",
        year_and_year: "[sd]. [sm] – [ed]. [em] [sy]",
      }
    "es_ES" =>
      {
        months: "enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre",
        weekdays: "domingo lunes martes miércoles jueves viernes sábado",
        one: "[weekday], [day] de [month] de [year]",
        month: "[sm] [sd]–[ed]",
        year: "[sm] [sd] – [em] [ed]",
        years: "[sm] [sd], [sy] – [em] [ed], [ey]",
        month_and_year: "[sm] [sd]–[ed], [sy]",
        year_and_year: "[sm] [sd] – [em] [ed], [sy]",
      }
    "it_IT" =>
      {
        months: "gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre",
        weekdays: "domenica lunedì martedì mercoledì giovedì venerdì sabato",
        one: "[weekday] [day] [month] [year]",
        month: "[sm] [sd]–[ed]",
        year: "[sm] [sd] – [em] [ed]",
        years: "[sm] [sd], [sy] – [em] [ed], [ey]",
        month_and_year: "[sm] [sd]–[ed], [sy]",
        year_and_year: "[sm] [sd] – [em] [ed], [sy]",
      }
    "uk_UA" =>
      {
        months: "січня лютого березня квітня травня червня липня серпня вересня жовтня листопада грудня",
        weekdays: "неділя понеділок вівторок середа четвер п'ятниця субота",
        one: "[weekday], [day] [month] [year]",
        month: "[sm] [sd]–[ed]",
        year: "[sm] [sd] – [em] [ed]",
        years: "[sm] [sd], [sy] – [em] [ed], [ey]",
        month_and_year: "[sm] [sd]–[ed], [sy]",
        year_and_year: "[sm] [sd] – [em] [ed], [sy]",
      }
    "ro_RO" =>
      {
        months: "ianuarie februarie martie aprilie mai iunie iulie august septembrie octombrie noiembrie decembrie",
        weekdays: "duminică luni marți miercuri joi vineri sâmbătă",
        one: "[weekday], [day] [month] [year]",
        month: "[sd]–[ed] [sm]",
        year: "[sd] [sm] – [ed] [em]",
        years: "[sd] [sm] [sy] – [ed] [em] [ey]",
        month_and_year: "[sd]–[ed] [sm] [sy]",
        year_and_year: "[sd] [sm] – [ed] [em] [sy]",
      }
    "ja_JP" =>
      {
        months: "1 2 3 4 5 6 7 8 9 10 11 12",
        weekdays: "日 月 火 水 木 金 土",
        one: "[year]年[month]月[day]日([weekday])",
        month: "[sy]年[sm]月[sd]日〜[em]月[ed]日",
        year: "[sy]年[sm]月[sd]日〜[em]月[ed]日",
        years: "[sy]年[sm]月[sd]日〜[ey]年[em]月[ed]日",
        month_and_year: "[sy]年[sm]月[sd]日〜[em]月[ed]日",
        year_and_year: "[sy]年[sm]月[sd]日〜[em]月[ed]日",
      }
    _ =>
      {
        months: "January February March April May June July August September October November December",
        weekdays: "Sunday Monday Tuesday Wednesday Thursday Friday Saturday",
        one: "[weekday], [month] [day], [year]",
        month: "[sm] [sd]–[ed]",
        year: "[sm] [sd] – [em] [ed]",
        years: "[sm] [sd], [sy] – [em] [ed], [ey]",
        month_and_year: "[sm] [sd]–[ed], [sy]",
        year_and_year: "[sm] [sd] – [em] [ed], [sy]",
      }
  }
}

///|
/// The day or days of an event in words: "Friday, March 7, 2025" or "March 7–9". What isn't written
/// as a date stays as it is.
fn Site::long_date(self : Site, date : String) -> String {
  let how = dates_in(self.locale)
  let months = how.months.split(" ").map(m => m.to_owned()).to_array()
  let read = (day : String) => {
    match day.split("-").map(p => @web.cast_int(p.to_owned())).to_array() {
      [Some(y), Some(m), Some(d)] if day.length() == 10 &&
        // A year such as 2, which was mistyped, is written as it is. (2000 years on, a year has the same days.)
        day_text(y.to_int() + 2000, m.to_int(), d.to_int()) is Some(_) =>
        Some((y, m, d))
      _ => None
    }
  }
  let (from, to) = @web.cut(date, " - ")
  let fill = (text : String, parts : Array[(String, String)]) => {
    parts.fold(init=text, (text, p) => text.replace_all(old="[\{p.0}]", new=p.1))
  }
  match (read(from), to.map(read)) {
    (Some((y, m, d)), None) => {
      let days = how.weekdays.split(" ").map(w => w.to_owned()).to_array()
      let of = day_number(from).map(weekday).unwrap_or(0)
      fill(how.one, [
        ("weekday", days[of.to_int()]),
        ("month", months[m.to_int() - 1]),
        ("day", d.to_string()),
        ("year", y.to_string()),
      ])
    }
    (Some((sy, sm, sd)), Some(Some((ey, em, ed)))) => {
      let now = (self.db.now)().has_prefix("\{sy}-")
      let text = if sy != ey {
        how.years
      } else {
        match (sm == em, now) {
          (true, true) => how.month
          (true, false) => how.month_and_year
          (false, true) => how.year
          (false, false) => how.year_and_year
        }
      }
      fill(text, [
        ("sd", sd.to_string()),
        ("ed", ed.to_string()),
        ("sm", months[sm.to_int() - 1]),
        ("em", months[em.to_int() - 1]),
        ("sy", sy.to_string()),
        ("ey", ey.to_string()),
      ])
    }
    _ => date
  }
}
