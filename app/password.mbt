// The pages where someone who forgot their password chooses a new one. The admin's machine has them (server/resets.mbt), as
// that's where passwords are changed. They need nothing else from there: no scripts, and no files.

///|
/// Asks who it is. `link` is where to go once it's done.
pub fn password_asked(link : String, problem : String?) -> @web.Html {
  password_page("Password Reset", password_ask(link, problem))
}

///|
pub fn password_chosen(
  userid : String,
  token : String,
  problem : String?,
) -> @web.Html {
  password_page("New password", password_choose(userid, token, problem))
}

///|
/// Something to read, and somewhere to go from there.
pub fn password_said(
  title : String,
  text : String,
  to : (String, String),
) -> @web.Html {
  let body = @web.Out::new()
  body.raw("<p>\{@web.escape(text)}</p>")
  body.raw("<p><a href=\"\{@web.escape(to.0)}\">\{@web.escape(to.1)}</a></p>")
  password_page(title, body.html())
}

///|
pub fn password_mailed(userid : String, address : String) -> @web.Html {
  password_mail(userid, address)
}
