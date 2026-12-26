///|
/// Rails' form builder, for the parts showcase uses. A field with an error gets the wrapper Rails
/// puts around it and around its label.
pub(all) struct Form {
  model : String
  errors : Array[FieldError]
}

///|
pub(all) struct FieldError {
  field : String
  message : String
}

///|
/// "Name can't be blank".
pub fn FieldError::full(self : FieldError) -> String {
  "\{humanize(self.field)} \{self.message}"
}

///|
/// `heat_cost` as "Heat cost".
pub fn humanize(name : String) -> String {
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
  Some("\{self.model}_\{field}")
}

///|
/// The opening of a form. `patch`: it changes a record there already.
pub fn Form::open(
  self : Form,
  action~ : String,
  id~ : String,
  patch~ : Bool,
  multipart~ : Bool = false,
) -> Html {
  ignore(self)
  let start = tag("form", [
    ("class", Some("contents")),
    ("id", Some(id)),
    ("enctype", if multipart { Some("multipart/form-data") } else { None }),
    ("action", Some(action)),
    ("accept-charset", Some("UTF-8")),
    ("method", Some("post")),
  ])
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
pub fn Form::label(self : Form, field : String, text? : String) -> Html {
  self.marked(
    field,
    element(
      "label",
      [("for", self.id(field))],
      escaped(text.unwrap_or(humanize(field))),
    ),
  )
}

///|
const FIELD = "block shadow rounded-md border border-gray-200 outline-none px-3 py-2 mt-2 w-full"

///|
pub fn Form::text_field(self : Form, field : String, value : String?) -> Html {
  self.marked(
    field,
    tag("input", [
      ("class", Some(FIELD)),
      ("type", Some("text")),
      ("value", value),
      ("name", self.name(field)),
      ("id", self.id(field)),
    ]),
  )
}

///|
pub fn Form::number_field(self : Form, field : String, value : String?) -> Html {
  self.marked(
    field,
    tag("input", [
      ("step", Some("any")),
      ("value", value),
      ("class", Some(FIELD)),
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
) -> Html {
  let off = tag("input", [
    ("name", self.name(field)),
    ("type", Some("hidden")),
    ("value", Some("0")),
    ("autocomplete", Some("off")),
  ])
  let on = tag("input", [
    ("class", Some(class)),
    ("type", Some("checkbox")),
    ("value", Some("1")),
    flag("checked", checked),
    ("name", self.name(field)),
    ("id", self.id(field)),
  ])
  Html::raw(off.text() + on.text())
}

///|
/// A menu with a blank choice first. `options` are values and what's shown for them.
pub fn Form::select(
  self : Form,
  field : String,
  options : Array[(String, String)],
  value : String?,
) -> Html {
  let out = Out::new()
  out.raw("<option value=\"\" label=\" \"></option>")
  for o in options {
    out.put(
      element(
        "option",
        [flag("selected", value == Some(o.0)), ("value", Some(o.0))],
        escaped(o.1),
      ),
    )
  }
  self.marked(
    field,
    element(
      "select",
      [
        ("class", Some(FIELD)),
        ("name", self.name(field)),
        ("id", self.id(field)),
      ],
      out.html(),
    ),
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
