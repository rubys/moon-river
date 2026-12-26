///|
/// Checks names and passwords against the htpasswd file showcase writes, by running Apache's
/// `htpasswd`, which knows every format there.
priv struct Logins {
  file : String
  /// Sign-ins that were right, so the program runs once for each and not for every request.
  /// Forgotten when the file changes.
  mut known : Map[String, String]
  mut read_at : (Int64, Int32)
}

///|
fn Logins::new(file : String) -> Logins {
  { file, known: Map([]), read_at: (0, 0), }
}

///|
/// The name and password in an Authorization header.
fn basic(header : String) -> (String, String)? {
  guard header.strip_prefix("Basic ") is Some(coded) else { return None }
  let text = @utf8.decode_lossy(@base64.decode_lossy(coded.to_owned()))
  match @web.cut(text, ":") {
    (name, Some(password)) => Some((@web.strip(name), password))
    _ => None
  }
}

///|
/// The user an Authorization header is for, if its password is right.
async fn Logins::check(self : Logins, header : String) -> String? {
  guard basic(header) is Some((name, password)) &&
    name != "" &&
    !name.has_prefix("-") &&
    !password.contains("\n") else {
    return None
  }
  let changed = @fs.mtime(self.file)
  if changed != self.read_at {
    self.known = Map([])
    self.read_at = changed
  }
  if self.known.get(header) is Some(name) {
    return Some(name)
  }
  // The password goes to its input, not its arguments, which others on the machine could see.
  let (input, writer) = @process.write_to_process()
  let code = @async.with_timeout(5000, () => {
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        defer writer.close()
        writer.write("\{password}\n") catch {
          _ => ()
        }
      })
      @process.collect_output_merged(
        "htpasswd",
        ["-v", "-i", self.file, name],
        stdin=input,
      ).0
    })
  })
  if code != 0 {
    return None
  }
  if self.known.length() > 1000 {
    self.known = Map([])
  }
  self.known[header] = name
  Some(name)
}
