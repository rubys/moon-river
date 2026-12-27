///|
/// What someone has paid, listed for their page.
fn Site::payments_page(self : Site, page : Page, person : Int64) -> Page raise {
  let person : @rows.Person = find(self.db, person)
  page.showing(
    payments_index(
      self,
      page,
      person,
      @rows.select(self.db, "WHERE person_id = ? ORDER BY date DESC", [
        Integer(person.id),
      ]),
    ),
  )
}

///|
/// 2025-03-07 as Mar 07, 2025.
fn short_date(day : String) -> String {
  let months = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
    "Dec",
  ]
  guard day.split("-").map(p => p.to_owned()).to_array() is [year, month, date] &&
    months.get(@web.cast_int(month).unwrap_or(0).to_int() - 1) is Some(name) else {
    return day
  }
  "\{name} \{date}, \{year}"
}

///|
/// The start of a comment that's over 50 characters.
fn shortened(comment : String) -> String {
  let letters = comment.to_array()
  if letters.length() <= 50 {
    comment
  } else {
    "\{String::from_array(letters[:47])}..."
  }
}

///|
/// The form of a payment, new or not, with what was typed.
priv struct PaymentForm {
  id : Int64?
  form : @web.Form
  person : @rows.Person
  amount : String?
  date : String?
  comment : String?
}

///|
/// How the form shows an amount: as Rails does, 950.0 or 12.25.
fn amount_text(amount : @db.Money) -> String {
  let text = amount.plain()
  text.strip_suffix("0").map(t => t.to_owned()).unwrap_or(text)
}

///|
/// How a field looks, wrong or not.
fn PaymentForm::look(self : PaymentForm, field : String) -> String {
  let wrong = self.form.errors.iter().any(e => e.field == field)
  "block shadow-sm rounded-md border px-3 py-2 mt-2 w-full \{if wrong { "border-red-400 focus:outline-red-600" } else { "border-gray-400 focus:outline-blue-600" }}"
}

///|
fn Site::payment_form(
  self : Site,
  person : Int64,
  payment : @rows.Payment,
) -> PaymentForm raise {
  {
    id: if payment.id == 0 {
      None
    } else {
      Some(payment.id)
    },
    form: { model: "payment", errors: [], },
    person: find(self.db, person),
    amount: payment.amount.map(amount_text),
    date: payment.date,
    comment: payment.comment,
  }
}

///|
/// The form for a new payment, made today unless it says.
fn Site::payment_new(self : Site, page : Page, person : Int64) -> Page raise {
  let today = (self.db.now)()[:10].to_owned()
  let new : @rows.Payment = { ..@rows.Row::blank(), date: Some(today), }
  page.showing(payment_page(self, self.payment_form(person, new)))
}

///|
/// Someone's payment. Not found if it's somebody else's.
fn Site::payment(
  self : Site,
  person : Int64,
  id : Int64,
) -> @rows.Payment raise {
  let _ : @rows.Person = find(self.db, person)
  let payment : @rows.Payment = find(self.db, id)
  guard payment.person_id == person else { raise NotFound }
  payment
}

///|
fn Site::payment_edit(
  self : Site,
  page : Page,
  person : Int64,
  id : Int64,
) -> Page raise {
  let payment = self.payment(person, id)
  page.showing(payment_page(self, self.payment_form(person, payment)))
}

///|
/// What was typed as an amount, if it's a number and nothing else: "1,000" and "$5" aren't.
fn amount_typed(typed : String) -> @db.Money? {
  let typed = @web.strip(typed)
  guard typed.iter().all(c => c is ('0'..<='9' | '+' | '-' | '.' | 'e' | 'E')) else {
    return None
  }
  let _ = @string.parse_double(typed) catch { _ => return None }
  @db.cast_money(typed)
}

///|
/// A day as a browser sends it, 2025-03-07, if there is such a day.
fn real_day(typed : String) -> String? {
  guard typed.split("-").map(p => @web.cast_int(p.to_owned())).to_array()
    is [Some(year), Some(month), Some(day)] else {
    return None
  }
  day_text(year.to_int(), month.to_int(), day.to_int())
}

///|
/// Saves a payment, new or not.
fn Site::payment_save(
  self : Site,
  page : Page,
  person : Int64,
  was : @rows.Payment?,
  form : @web.Fields,
) -> Answer raise {
  let before = self.payment_form(person, was.unwrap_or(@rows.Row::blank()))
  let typed = {
    ..before,
    amount: form.text("amount").map(t => Some(t)).unwrap_or(before.amount),
    date: form.text("date").map(t => Some(t)).unwrap_or(before.date),
    comment: form.text("comment").map(t => Some(t)).unwrap_or(before.comment),
  }
  let errors : Array[@web.FieldError] = []
  let amount = amount_typed(typed.amount.unwrap_or(""))
  if blank(typed.amount) {
    errors.push({ field: "amount", message: "can't be blank", })
  }
  if amount is None {
    errors.push({ field: "amount", message: "is not a number", })
  }
  let date = typed.date.bind(real_day)
  if date is None {
    errors.push({ field: "date", message: "can't be blank", })
  }
  if !errors.is_empty() {
    let form = { ..typed, form: { ..typed.form, errors, }, date, }
    return page.showing(payment_page(self, form)).answer(self, status=422)
  }
  let comment = typed.comment
  let what = match was {
    Some(was) => {
      ignore(@rows.update(self.db, was, { ..was, amount, date, comment, }))
      "updated"
    }
    None => {
      let new : @rows.Payment = {
        ..@rows.Row::blank(),
        person_id: person,
        amount,
        date,
        comment,
      }
      ignore(@rows.insert(self.db, new))
      "created"
    }
  }
  self.redirect(
    self.payments_path(person),
    notice="Payment was successfully \{what}.",
  )
}

///|
fn Site::payment_destroy(
  self : Site,
  person : Int64,
  id : Int64,
) -> Answer raise {
  let payment = self.payment(person, id)
  ignore(self.db.transaction(() => destroy(self.db, "payments", [payment.id])))
  self.redirect(
    self.payments_path(person),
    status=303,
    notice="Payment was successfully destroyed.",
  )
}
