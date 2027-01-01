// Email, from the admin's machine only. It's handed to a mail server (smtp.mbt), or put in a folder, as a file that a mail program can open.

///|
priv struct Mailer {
  to : Out
  from : String
  /// Where answers go, if not there.
  reply : String?
  /// The only user ids that are written to, or None for everyone.
  only : Array[String]?
}

///|
/// Where emails go.
priv enum Out {
  Folder(String)
  Server(Post)
}

///|
/// As the environment has it. MAIL_ONLY has to be there: a trial may have the addresses of people who know nothing of it.
fn mailer() -> Mailer? raise {
  let out = match (post(), env("MAIL_DIR")) {
    (Some(post), None) => Server(post)
    (None, Some(folder)) => Folder(folder)
    (None, None) => return None
    (Some(_), Some(_)) =>
      fail(
        "MAIL_SERVER and MAIL_DIR are both set: emails go to one or the other",
      )
  }
  let from = match (out, env("MAIL_FROM")) {
    (_, Some(from)) if is_address(bare(from)) => from
    (Folder(_), None) => "Showcase <showcase@localhost>"
    _ => fail("MAIL_FROM has to be an email address, or NAME <ADDRESS>")
  }
  let only = match env("MAIL_ONLY") {
    Some("*") => None
    Some(names) =>
      Some(names.split(",").map(name => @web.strip(name.to_owned())).collect())
    None =>
      fail("MAIL_ONLY isn't set: the user ids that may be written to, or *")
  }
  let reply = env("MAIL_REPLY_TO")
  if reply is Some(address) && !is_address(address) {
    fail("MAIL_REPLY_TO has to be an email address")
  }
  Some({ to: out, only, from, reply, })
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
    "From: \{in_header(@web.strip(@web.cut(self.from, "<").0))} <\{bare(self.from)}>",
    "To: <\{to}>",
    ..match self.reply {
      Some(reply) => ["Reply-To: <\{reply}>"]
      None => []
    },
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
  let email = self.write(to, subject, text, page, id)
  let folder = match self.to {
    Folder(folder) => folder
    Server(post) => {
      post.send(self.from, to, email)
      return
    }
  }
  @fs.mkdir(folder, recursive=true, allow_exist=true, permission=0o700)
  let file = "\{folder}/\{id}"
  @fs.write_file(
    file,
    @utf8.encode(email),
    create_mode=CreateOrTruncate,
    permission=0o600,
  )
  @fs.rename(file, "\{folder}/\{@cloud.moment(clock() / 1000)}-\{id[:8]}.eml")
}
