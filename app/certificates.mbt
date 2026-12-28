// Certificates: a template that's uploaded, once for each student, with their name on it.

///|
fn Site::certificates_form(
  self : Site,
  page : Page,
  problem : String?,
) -> Page raise {
  let studios = self.db
    .query("SELECT id, name FROM studios ORDER BY name", [])
    .map(r => (r[0].int().unwrap_or(0), r[1].text().unwrap_or("")))
  page.showing(certificates_page(self, studios, problem))
}

///|
/// The menu of a studio's students, once it's chosen.
fn Site::student_list(self : Site, studio : String?) -> Answer raise {
  let students : Array[@rows.Person] = @rows.select(
    self.db,
    "WHERE type = 'Student' AND studio_id = ? ORDER BY name",
    [Integer(studio.bind(@web.cast_int).unwrap_or(0))],
  )
  let menu : Broadcast = {
    stream: "",
    action: "replace",
    target: "select-person",
    content: student_menu(students),
  }
  { response: menu.response(), broadcasts: [], }
}

///|
/// For all students, a studio's, or one.
fn Site::certificates(
  self : Site,
  page : Page,
  params : @web.Params,
) -> Answer raise {
  let refuse = problem => {
    self.certificates_form(page, Some(problem)).answer(self, status=422)
  }
  guard params.file("template") is Some(template) else {
    return refuse("template file is required.")
  }
  let picture = template.content_type.has_prefix("image/")
  guard picture || template.content_type == "application/pdf" else {
    return refuse("template must be a PDF or image file.")
  }
  let chosen = name => {
    params
    .get(name)
    .filter(id => !@web.is_blank(id))
    .map(id => @web.cast_int(id).unwrap_or(0))
  }
  let (which, args) : (String, Array[@db.Value]) = match
    (chosen("person_id"), chosen("studio_id")) {
    (Some(person), _) => (" AND people.id = ?", [Integer(person)])
    (None, Some(studio)) => (" AND people.studio_id = ?", [Integer(studio)])
    _ => ("", [])
  }
  let people : Array[@rows.Person] = @rows.select(
    self.db,
    "INNER JOIN studios ON studios.id = people.studio_id WHERE people.type = 'Student'\{which} ORDER BY studios.name, people.name",
    args,
  )
  // In points, from the bottom left of the page.
  let number = (name, default : Int64, least : Int64) => {
    let n = chosen(name).unwrap_or(default)
    Json::number((if n < least { least } else { n }).to_double())
  }
  let color = params
    .get("font-color")
    .unwrap_or("")
    .split(" ")
    .filter(part => part != "")
    .map(part => {
      let n = @web.cast_int(part.to_owned()).unwrap_or(0)
      Json::number(
        (if n < 0 { 0L } else if n > 255 { 255L } else { n }).to_double(),
      )
    })
    .to_array()
  let answer = self.print("certificates", params.get("papersize"), {
    "names": text_list(people.map(p => display_name(p.name))),
    "picture": Json::boolean(picture),
    "pages": number("pages", 1, 1),
    "x": number("x", 320, 0),
    "y": number("y", 222, 0),
    "width": number("width", 375, 1),
    "height": number("height", 58, 1),
    "size": number("font-size", 32, 1),
    "color": Json::array(
      if color.length() == 3 {
        color
      } else {
        [Json::number(0), Json::number(0), Json::number(0)]
      },
    ),
  })
  let instead = refuse(
    "that template can't be read. Try saving it as a PDF without a password, or as a PNG or JPEG.",
  )
  {
    ..answer,
    response: {
      ..answer.response,
      sent: [("template", template.data)],
      instead: instead.response.body,
      zip: [],
    },
  }
}
