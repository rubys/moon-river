// PDFs, made by Typst from the templates in typst/. A path that ends in .typst answers with what Typst
// needs, which the print server asks for; the server here makes the PDF itself if nothing in front does.

///|
/// `data`: what's to be shown, besides what every template has. `images`: others that it uses, from public.
fn Site::print(
  self : Site,
  template : String,
  papersize : String?,
  data : Map[String, Json],
  images~ : Array[String] = [],
) -> Answer raise {
  let event = self.event()
  let paper = [papersize, self.papersize]
    .iter()
    .find_first(p => !blank(p))
    .unwrap_or(None)
    .unwrap_or("letter")
  let logo = match self.logo.rev_find(".") {
    Some(dot) => "logo\{self.logo[dot:].to_owned().to_lower()}"
    None => "logo"
  }
  let all : Map[String, Json] = {
    "event": Json::string(event.name),
    "location": Json::array(
      lines_of(event.location.unwrap_or("")).map(line => Json::string(line)),
    ),
    "date": json_text(event.date.map(date => self.long_date(date))),
    "paper": Json::string(paper),
    "scale": Json::number(scale(event.font_size)),
    "heading_font": Json::null(),
    "logo": Json::string(logo),
  }
  for name, value in data {
    all[name] = value
  }
  let files = [
    ("main.typ", "typst/\{template}.typ"),
    ("common.typ", "typst/common.typ"),
    ("Inter-Bold.ttf", "public/fonts/Inter-Bold.ttf"),
    ("Inter-Regular.ttf", "public/fonts/Inter-Regular.ttf"),
    ..images.map(image => (image, "public/\{image}")),
    (logo, "public/\{self.logo}"),
  ]
  { response: @web.Response::typst(Json::object(all), files), broadcasts: [], }
}

///|
/// The lines that have something on them.
fn lines_of(text : String) -> Array[String] {
  text
  .split("\n")
  .map(line => @web.strip(line.to_owned()))
  .filter(line => line != "")
  .to_array()
}

///|
/// How large the event wants its text, such as 1.25 for "125%".
fn scale(font_size : String) -> Double {
  guard @web.cut(@web.strip(font_size), "%") is (number, Some(_)) &&
    number != "" &&
    number.iter().all(c => c is ('0'..='9' | '.')) else {
    return 1.0
  }
  @string.parse_double(number) / 100.0 catch {
    _ => 1.0
  }
}

///|
/// What dancers wear on their backs.
fn Site::back_numbers(self : Site, papersize : String?) -> Answer raise {
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE back IS NOT NULL ORDER BY back",
    [],
  )
  let people = people.map(person => {
    let shown : Json = {
      "back": json_int(person.back),
      "name": display_name(person.name),
      "professional": person.type_ == Some("Professional"),
    }
    shown
  })
  self.print("back-numbers", papersize, { "people": Json::array(people) }, images=[
    "arthur-murray-dance-studio.png",
  ])
}

///|
/// A label for everybody: by studio, then the event's own staff.
fn Site::labels(self : Site, papersize : String?) -> Answer raise {
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE studio_id IS NOT NULL ORDER BY studio_id = 0, (SELECT name FROM studios WHERE id = studio_id), name COLLATE NOCASE",
    [],
  )
  let studios = names_by_id(self.db, "SELECT id, name FROM studios", [])
  let people = people.map(person => {
    let staff = person.studio_id == Some(0)
    let shown : Json = {
      "name": display_name(person.name),
      "studio": json_text(
        person.studio_id.map(id => studios.get(id)).unwrap_or(None),
      ),
      "back": if staff { Json::null() } else { json_int(person.back) },
      "staff": json_text(if staff { person.type_ } else { None }),
    }
    shown
  })
  self.print("labels", papersize, { "people": Json::array(people) })
}

///|
fn json_int(n : Int64?) -> Json {
  match n {
    Some(n) => Json::number(n.to_double())
    None => Json::null()
  }
}

///|
fn json_text(text : String?) -> Json {
  match text {
    Some(text) => Json::string(text)
    None => Json::null()
  }
}
