// Email, from the admin's machine only. For now each is put in a folder, as a file that a mail program can open.

///|
priv struct Mailer {
  folder : String
  from : String
  /// The only user ids that are written to, or None for everyone.
  only : Array[String]?
}

///|
/// As the environment has it. MAIL_ONLY has to be there: a trial may have the addresses of people who know nothing of it.
fn mailer() -> Mailer? raise {
  guard env("MAIL_DIR") is Some(folder) else { return None }
  let only = match env("MAIL_ONLY") {
    Some("*") => None
    Some(names) =>
      Some(names.split(",").map(name => @web.strip(name.to_owned())).collect())
    None =>
      fail("MAIL_ONLY isn't set: the user ids that may be written to, or *")
  }
  Some({
    folder,
    only,
    from: env("MAIL_FROM").unwrap_or("Showcase <showcase@localhost>"),
  })
}

///|
fn Mailer::may(self : Mailer, userid : String) -> Bool {
  match self.only {
    None => true
    Some(names) => names.contains(userid)
  }
}

///|
/// Whether it's one address, that can't be taken for more than that in an email's first lines.
fn is_address(text : String) -> Bool {
  text
  .iter()
  .all(c => c > ' ' && c < '\u{7f}' && !"<>()[],;:\\\"".contains_char(c)) &&
  text.split("@").collect() is [before, after] &&
  before != "" &&
  after.contains(".")
}

///|
/// Text in an email's first lines, where only plain letters may be.
fn in_header(text : String) -> String {
  if text.iter().all(c => c >= ' ' && c < '\u{7f}') {
    text
  } else {
    "=?UTF-8?B?\{@base64.encode(@utf8.encode(text))}?="
  }
}

///|
/// In lines that are short enough for email.
fn in_lines(text : String) -> String {
  let coded = @base64.encode(@utf8.encode(text))
  let lines = []
  for at = 0; at < coded.length(); at = at + 76 {
    lines.push(coded[at:@cmp.minimum(at + 76, coded.length())].to_owned())
  }
  lines.join("\r\n")
}

///|
/// 01 Jan 2027 09:05:07 +0000, from seconds.
fn mail_date(now : Int64) -> String {
  let at = @cloud.moment(now)
  let months = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
    "Dec",
  ]
  let month = months[(@web.cast_int(at[4:6].to_owned()).unwrap_or(1) - 1).to_int()]
  "\{at[6:8]} \{month} \{at[:4]} \{at[9:11]}:\{at[11:13]}:\{at[13:15]} +0000"
}

///|
/// An email, as it's sent: the same as text and as a page.
fn Mailer::write(
  self : Mailer,
  to : String,
  subject : String,
  text : String,
  page : String,
  id : String,
) -> String {
  let part = (kind : String, said : String) => {
    "--\{id}\r\nContent-Type: \{kind}; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\n\{in_lines(said)}\r\n"
  }
  [
    "From: \{self.from}",
    "To: <\{to}>",
    "Subject: \{in_header(subject)}",
    "Date: \{mail_date(clock() / 1000)}",
    "Message-ID: <\{id}@moon-river>",
    "MIME-Version: 1.0",
    "Content-Type: multipart/alternative; boundary=\"\{id}\"",
    "",
    "",
  ].join("\r\n") +
  part("text/plain", text) +
  part("text/html", page) +
  "--\{id}--\r\n"
}

///|
async fn Mailer::send(
  self : Mailer,
  to : String,
  subject : String,
  text : String,
  page : String,
) -> Unit {
  if !is_address(to) {
    fail("it isn't an email address")
  }
  // (Its name isn't the secret that's in it.)
  let id = secret()
  @fs.mkdir(self.folder, recursive=true, allow_exist=true, permission=0o700)
  let file = "\{self.folder}/\{id}"
  @fs.write_file(
    file,
    @utf8.encode(self.write(to, subject, text, page, id)),
    create_mode=CreateOrTruncate,
    permission=0o600,
  )
  @fs.rename(
    file,
    "\{self.folder}/\{@cloud.moment(clock() / 1000)}-\{id[:8]}.eml",
  )
}
