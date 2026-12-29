///|
/// Rails' form builder, for the parts showcase uses. A field with an error gets the wrapper Rails
/// puts around it and around its label.
pub(all) struct Form {
  model : String
  errors : Array[FieldError]
}

///|
#derive(Eq)
pub(all) struct FieldError {
  field : String
  message : String
}

///|
/// "Name can't be blank". One about nothing in particular is for `base`.
pub fn FieldError::full(self : FieldError) -> String {
  if self.field == "base" {
    return self.message
  }
  "\{humanize(self.field)} \{self.message}"
}

///|
/// `heat_cost` as "Heat cost", and `studio_id` as "Studio".
pub fn humanize(name : String) -> String {
  let name = name.strip_suffix("_id").map(n => n.to_owned()).unwrap_or(name)
  let words = name.replace_all(old="_", new=" ").to_lower()
  if words == "" {
    ""
  } else {
    words[:1].to_owned().to_upper() + words[1:].to_owned()
  }
}

///|
fn Form::marked(self : Form, field : String, html : Html) -> Html {
  if self.errors.iter().any(e => e.field == field) {
    element("div", [("class", Some("field_with_errors"))], html)
  } else {
    html
  }
}

///|
fn Form::name(self : Form, field : String) -> String? {
  Some("\{self.model}[\{field}]")
}

///|
fn Form::id(self : Form, field : String) -> String? {
  Some(id_for("\{self.model}[\{field}]"))
}

///|
/// The opening of a form. `patch`: it changes a record there already.
pub fn Form::open(
  self : Form,
  action~ : String,
  id? : String,
  patch~ : Bool,
  multipart~ : Bool = false,
  class~ : String? = Some("contents"),
  data~ : Array[(String, String?)] = [],
) -> Html {
  ignore(self)
  let start = tag(
    "form",
    [
      ..data.map(d => ("data-\{d.0}", d.1)),
      ("class", class),
      ("id", id),
      ("enctype", if multipart { Some("multipart/form-data") } else { None }),
      ("action", Some(action)),
      ("accept-charset", Some("UTF-8")),
      ("method", Some("post")),
    ],
  )
  if patch {
    Html::raw(start.text() + hidden("_method", "patch").text())
  } else {
    start
  }
}

///|
pub fn hidden(name : String, value : String) -> Html {
  tag("input", [
    ("type", Some("hidden")),
    ("name", Some(name)),
    ("value", Some(value)),
    ("autocomplete", Some("off")),
  ])
}

///|
pub fn Form::label(
  self : Form,
  field : String,
  text? : String,
  class? : String,
) -> Html {
  self.marked(
    field,
    element(
      "label",
      [("class", class), ("for", self.id(field))],
      escaped(text.unwrap_or(humanize(field))),
    ),
  )
}

///|
/// How a field looks.
pub const FIELD = "block shadow rounded-md border border-gray-200 outline-none px-3 py-2 mt-2 w-full"

///|
pub fn Form::text_field(
  self : Form,
  field : String,
  value : String?,
  placeholder? : String,
  pattern? : String,
  kind~ : String = "text",
  class~ : String = FIELD,
  required~ : Bool = false,
  disabled~ : Bool = false,
) -> Html {
  self.marked(
    field,
    tag("input", [
      ("placeholder", placeholder),
      ("pattern", pattern),
      flag("required", required),
      flag("disabled", disabled),
      ("class", Some(class)),
      ("type", Some(kind)),
      ("value", value),
      ("name", self.name(field)),
      ("id", self.id(field)),
    ]),
  )
}

///|
/// `whole`: only whole numbers, rather than any. `step`: only multiples of it.
pub fn Form::number_field(
  self : Form,
  field : String,
  value : String?,
  whole~ : Bool = false,
  step~ : String = "any",
  placeholder? : String,
  min? : String,
  class~ : String = FIELD,
) -> Html {
  self.marked(
    field,
    tag("input", [
      ("step", if whole { None } else { Some(step) }),
      ("placeholder", placeholder),
      ("min", min),
      ("value", value),
      ("class", Some(class)),
      ("type", Some("number")),
      ("name", self.name(field)),
      ("id", self.id(field)),
    ]),
  )
}

///|
pub fn Form::file_field(self : Form, field : String, accept? : String) -> Html {
  self.marked(
    field,
    tag("input", [
      ("accept", accept),
      ("class", Some(FIELD)),
      ("type", Some("file")),
      ("name", self.name(field)),
      ("id", self.id(field)),
    ]),
  )
}

///|
/// A check box, and the hidden 0 that's sent when it isn't checked.
pub fn Form::check_box(
  self : Form,
  field : String,
  checked~ : Bool,
  class~ : String,
  data~ : Array[(String, String)] = [],
) -> Html {
  let off = tag("input", [
    ("name", self.name(field)),
    ("type", Some("hidden")),
    ("value", Some("0")),
    ("autocomplete", Some("off")),
  ])
  let on = tag(
    "input",
    [
      ..data.map(d => ("data-\{d.0}", Some(d.1))),
      ("class", Some(class)),
      ("type", Some("checkbox")),
      ("value", Some("1")),
      flag("checked", checked),
      ("name", self.name(field)),
      ("id", self.id(field)),
    ],
  )
  Html::raw(off.text() + on.text())
}

///|
/// A field that isn't shown.
pub fn Form::hidden(
  self : Form,
  field : String,
  value : String,
  data~ : Array[(String, String)] = [],
) -> Html {
  tag(
    "input",
    [
      ..data.map(d => ("data-\{d.0}", Some(d.1))),
      ("value", Some(value)),
      ("autocomplete", Some("off")),
      ("type", Some("hidden")),
      ("name", self.name(field)),
      ("id", self.id(field)),
    ],
  )
}

///|
pub fn Form::radio_button(
  self : Form,
  field : String,
  value : String,
  checked~ : Bool,
  class? : String,
  disabled~ : Bool = false,
) -> Html {
  // Its id ends with its value: spaces and dots as _, and only what's a letter in some language,
  // a digit, - or _ besides.
  let of_value = String::from_iter(
    value
    .to_lower()
    .iter()
    .map(c => if is_space(c) || c == '.' { '_' } else { c })
    .filter(c => c is ('a'..<='z' | '0'..<='9' | '-' | '_') || c >= '\u{c0}'),
  )
  tag("input", [
    flag("checked", checked),
    flag("disabled", disabled),
    ("class", class),
    ("type", Some("radio")),
    ("value", Some(value)),
    ("name", self.name(field)),
    ("id", self.id(field).map(id => "\{id}_\{of_value}")),
  ])
}

///|
pub fn Form::text_area(
  self : Form,
  field : String,
  value : String?,
  rows~ : Int32,
  placeholder? : String,
  class~ : String = FIELD,
) -> Html {
  self.marked(
    field,
    element(
      "textarea",
      [
        ("rows", Some(rows.to_string())),
        ("placeholder", placeholder),
        ("class", Some(class)),
        ("name", self.name(field)),
        ("id", self.id(field)),
      ],
      // Browsers drop a line break that comes first.
      Html::raw("\n\{escape(value.unwrap_or(""))}"),
    ),
  )
}

///|
/// A menu's choices: values and what's shown for them. `blank`: what a first, empty choice says, if
/// there's to be one.
pub fn choices(
  options : Array[(String, String)],
  value : String?,
  blank? : String,
) -> Html {
  let out = Out::new()
  match blank {
    Some("") => out.raw("<option value=\"\" label=\" \"></option>")
    Some(text) =>
      out.put(element("option", [("value", Some(""))], escaped(text)))
    None => ()
  }
  for o in options {
    out.put(
      element(
        "option",
        [flag("selected", value == Some(o.0)), ("value", Some(o.0))],
        escaped(o.1),
      ),
    )
  }
  out.html()
}

///|
/// A menu of `options`, which are values and what's shown for them. `blank`: what a first, empty
/// choice says, or None to have to choose.
pub fn Form::select(
  self : Form,
  field : String,
  options : Array[(String, String)],
  value : String?,
  blank~ : String? = Some(""),
  class~ : String = FIELD,
  title? : String,
  data~ : Array[(String, String)] = [],
  disabled~ : Bool = false,
) -> Html {
  self.marked(
    field,
    element(
      "select",
      [
        ("title", title),
        flag("disabled", disabled),
        ..data.map(d => ("data-\{d.0}", Some(d.1))),
        ("class", Some(class)),
        ("name", self.name(field)),
        ("id", self.id(field)),
      ],
      choices(options, value, blank?),
    ),
  )
}

///|
/// The id Rails gives a field by its name: `person[options][3]` as person_options_3.
pub fn id_for(name : String) -> String {
  String::from_iter(
    name
    .iter()
    .filter(c => c != ']')
    .map(c => {
      match c {
        'a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | ':' | '.' => c
        _ => '_'
      }
    }),
  )
}

///|
/// Rails' `select_tag`: a menu that isn't one of a record's fields.
pub fn select_tag(
  name : String,
  options : Array[(String, String)],
  value : String?,
  class~ : String,
  blank? : String,
  data~ : Array[(String, String)] = [],
  disabled~ : Bool = false,
) -> Html {
  element(
    "select",
    [
      ("name", Some(name)),
      ("id", Some(id_for(name))),
      ("class", Some(class)),
      flag("disabled", disabled),
      ..data.map(d => ("data-\{d.0}", Some(d.1))),
    ],
    choices(options, value, blank?),
  )
}

///|
/// What the page says when a record wasn't saved.
pub fn Form::error_list(self : Form, model : String) -> Html {
  if self.errors.is_empty() {
    return Html::empty()
  }
  let out = Out::new()
  let n = self.errors.length()
  out.raw(
    "<div id=\"error_explanation\" class=\"bg-red-50 text-red-500 px-3 py-2 font-medium rounded-lg mt-3\"><h2>",
  )
  out.put(
    "\{n} \{if n == 1 { "error" } else { "errors" }} prohibited this \{model} from being saved:",
  )
  out.raw("</h2><ul>")
  for e in self.errors {
    out.put(element("li", [], escaped(e.full())))
  }
  out.raw("</ul></div>")
  out.html()
}
