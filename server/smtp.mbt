// Sending an email by way of someone's mail server, as a mail program does: over TLS from the start (port 465), with a name and a password.

///|
priv struct Post {
  host : String
  port : Int32
  user : String
  password : String
  /// Whose word is taken for who the server is.
  trust : @tls.TrustedRoot
  /// How long to wait before it's tried again, if it couldn't be handed over.
  again : Int64
}

///|
/// MAIL_SERVER is HOST or HOST:PORT. The password only goes there over TLS, to who can show that it's that host.
fn post() -> Post? raise {
  guard env("MAIL_SERVER") is Some(server) else { return None }
  guard env("MAIL_USER") is Some(user) && env("MAIL_PASSWORD") is Some(password) else {
    fail("MAIL_SERVER is set, and MAIL_USER or MAIL_PASSWORD isn't")
  }
  let (host, port) = @web.cut(server, ":")
  let port = match port {
    None => 465
    Some(port) =>
      match @web.cast_int(port) {
        Some(port) if port > 0 && port < 65536 => port.to_int()
        _ => fail("MAIL_SERVER has to be HOST or HOST:PORT")
      }
  }
  Some({
    host,
    port,
    user,
    password,
    trust: match env("MAIL_TRUST") {
      Some(file) => CustomPemFile(file)
      None => SystemRoot
    },
    again: milliseconds("MAIL_AGAIN_AFTER", 10_000),
  })
}

///|
/// The server won't have it, and won't later either.
priv suberror Returned {
  Returned(String)
}

///|
/// Waits for an answer, which may have several lines, and has to begin with `want`. Only its number is told: the rest may have an address in it.
async fn answered(connection : @tls.Tls, want : String, after : String) -> Unit {
  for ;; {
    guard connection.read_until("\r\n") is Some(line) && line.length() >= 3 else {
      fail("the mail server hung up after \{after}")
    }
    if line.length() > 3 && line[3] == '-' {
      continue
    }
    if line.has_prefix(want) {
      return
    }
    let why = "the mail server answered \{line[:3]} to \{after}"
    if line.has_prefix("5") {
      raise Returned(why)
    }
    fail(why)
  }
}

///|
/// An address by itself, from `Showcase <showcase@example.com>`.
fn bare(address : String) -> String {
  match @web.cut(address, "<") {
    (_, Some(rest)) => @web.cut(rest, ">").0
    (address, None) => @web.strip(address)
  }
}

///|
async fn Post::hand_over(
  self : Post,
  from : String,
  to : String,
  email : String,
) -> Unit {
  let tcp = @socket.Tcp::connect_to_host(self.host, port=self.port)
  defer tcp.close()
  let connection = @tls.Tls::client(tcp, host=self.host, trust=self.trust)
  defer connection.close()
  let say = (line : String) => connection.write(@utf8.encode("\{line}\r\n"))
  answered(connection, "220", "being called")
  say("EHLO moon-river")
  answered(connection, "250", "EHLO")
  say(
    "AUTH PLAIN \{@base64.encode(@utf8.encode("\u{0}\{self.user}\u{0}\{self.password}"))}",
  )
  answered(connection, "235", "the name and password")
  say("MAIL FROM:<\{bare(from)}>")
  answered(connection, "250", "who it's from")
  say("RCPT TO:<\{to}>")
  answered(connection, "25", "who it's to")
  say("DATA")
  answered(connection, "354", "DATA")
  // A line with only a dot would end it.
  say(
    email
    .split("\r\n")
    .map(line => if line.has_prefix(".") { ".\{line}" } else { line.to_owned() })
    .join("\r\n") +
    "\r\n.",
  )
  answered(connection, "250", "the email")
  // It has it now, whatever happens to this.
  say("QUIT") catch {
    e if @async.is_being_cancelled() => raise e
    _ => ()
  }
}

///|
/// Hands an email over, and tries twice more if that fails and may not the next time.
async fn Post::send(
  self : Post,
  from : String,
  to : String,
  email : String,
) -> Unit {
  for tries = 1; ; tries = tries + 1 {
    try {
      @async.with_timeout(30_000, () => self.hand_over(from, to, email))
      return
    } catch {
      e if @async.is_being_cancelled() => raise e
      Returned(why) => fail(why)
      e => {
        if tries == 3 {
          raise e
        }
        note("WARN", "an email isn't sent yet, try \{tries}: \{e}")
        @async.sleep((self.again * tries.to_int64()).to_int())
      }
    }
  }
}
