///|
/// The cloud, if this machine has a key to it: what Fly gives an app that has a bucket.
fn cloud() -> @cloud.Cloud? {
  match
    (env("AWS_ACCESS_KEY_ID"), env("AWS_SECRET_ACCESS_KEY"), env("BUCKET_NAME")) {
    (Some(id), Some(secret), Some(bucket)) =>
      Some({
        endpoint: env("AWS_ENDPOINT_URL_S3").unwrap_or(
          "https://fly.storage.tigris.dev",
        ),
        bucket,
        region: env("AWS_REGION").unwrap_or("auto"),
        id,
        secret,
      })
    _ => None
  }
}

///|
/// How long a signed address is good for: a song that's paused may be a while.
const LASTING = 21600

///|
/// Signs addresses as of when they're asked for.
fn signer(cloud : @cloud.Cloud) -> (String, String) -> String {
  (meth, key) => {
    let now = (@env.now() / 1000UL).reinterpret_as_int64()
    cloud.address(meth, key, now~, lasting=LASTING)
  }
}

///|
/// What every request to the cloud has to say. Tigris keeps a bucket in many places at once. Without this, one place can be seconds behind
/// another, and two that each add a file by the same name are both told that they did. Others take no notice of it.
fn strictly(
  headers : Map[@http.CaseInsensitiveString, String],
) -> Map[@http.CaseInsensitiveString, String] {
  headers["X-Tigris-Consistent"] = "true"
  headers
}

///|
/// Starts putting a file of `size` bytes at a signed address: what's in it is to be written, and the client closed.
/// S3 refuses a file that it isn't told the size of, and the library leaves that out unless it's given for the request itself.
async fn putting(
  url : String,
  size : Int64,
  headers : Map[@http.CaseInsensitiveString, String],
) -> @http.Client {
  let (host, path) = match url.split("://").to_array() {
    [scheme, rest] => {
      guard rest.find("/") is Some(at) else { fail("no path in \{url}") }
      ("\{scheme}://\{rest[:at]}", rest[at:].to_owned())
    }
    _ => fail("no address: \{url}")
  }
  let client = @http.Client(host, headers=strictly(headers))
  errdefer client.close()
  client.request(Put, path, extra_headers={ "Content-Length": size.to_string() })
  client
}

///|
/// Puts all of it there, and has the answer.
async fn put(
  url : String,
  bytes : Bytes,
  headers : Map[@http.CaseInsensitiveString, String],
) -> @http.Response {
  let client = putting(url, bytes.length().to_int64(), headers)
  defer client.close()
  client..write(bytes).end_request()
}

///|
/// Sends what's only on this machine's disk to the cloud. What isn't sent will be tried again when there's
/// next something to send.
async fn upload(site : @app.Site, sign : (String, String) -> String) -> Unit {
  for file in site.unsent() {
    guard @fs.exists(file.path) else { continue }
    let f = @fs.open(file.path, mode=ReadOnly)
    defer f.close()
    let client = putting(sign("PUT", file.key), f.size(), {
      "Content-Type": file.kind,
    })
    defer client.close()
    let response = client..write_reader(f).end_request()
    if response.code != 200 {
      note("ERROR", "\{file.key} not sent to the cloud: \{response.code}")
      return
    }
    site.sent(file)
  }
}

///|
/// Whether a file is there to be sent, and as long as it's said to be.
async fn there(source : @web.Source) -> (@web.Source, Int64)? {
  match source {
    Here(bytes) => Some((source, bytes.length().to_int64()))
    File(path) if @fs.exists(path) => {
      let f = @fs.open(path, mode=ReadOnly)
      defer f.close()
      Some((source, f.size()))
    }
    File(_) => None
    Address(url, size) => {
      let (response, client) = @http.get_stream(
        url,
        headers=strictly({ "Range": "bytes=0-0" }),
      )
      defer client.close()
      if response.code is (200 | 206) {
        Some((source, size))
      } else {
        None
      }
    }
  }
}

///|
suberror Refused {
  Refused(Int32)
}

///|
/// A file that's coming from the cloud.
struct Download {
  url : String
  /// How much of it has come.
  mut at : Int64
  mut client : @http.Client?
}

///|
fn Download::close(self : Download) -> Unit {
  if self.client is Some(client) {
    client.close()
    self.client = None
  }
}

///|
/// The next `n` bytes. If the connection is lost, or nothing comes, it carries on from there with another.
async fn Download::next(self : Download, n : Int32) -> Bytes {
  let bytes = @async.retry(FixedDelay(500), max_retry=4, () => {
    @async.with_timeout(20000, () => {
      let client = match self.client {
        Some(client) => client
        None => {
          let (response, client) = @http.get_stream(
            self.url,
            headers=strictly({ "Range": "bytes=\{self.at}-" }),
          )
          self.client = Some(client)
          if response.code != 206 {
            raise Refused(response.code)
          }
          client
        }
      }
      client.read_exactly(n)
    }) catch {
      e => {
        self.close()
        raise e
      }
    }
  })
  self.at += n.to_int64()
  bytes
}

///|
/// A file's `size` bytes, a block at a time. `next` gives so many more of them.
async fn pour(
  conn : @http.ServerConnection,
  zip : @cloud.Zip,
  size : Int64,
  next : async (Int32) -> Bytes,
) -> Unit {
  let mut left = size
  while true {
    let n = @cmp.minimum(left, @cloud.BLOCK.to_int64()).to_int()
    let data = if n > 0 { next(n) } else { b"" }
    left -= n.to_int64()
    conn.write(zip.block(data, last=left == 0))
    conn.write(data)
    if left == 0 {
      break
    }
  }
}

///|
/// Sends a ZIP, taking what's in it from where it is as it goes. Whatever isn't there is left out, and the ZIP
/// has a list of those. One that can't be finished is cut short, which a browser shows as a failed download.
async fn send_zip(
  conn : @http.ServerConnection,
  head : Bool,
  files : Array[(String, @web.Source)],
  headers : Map[@http.CaseInsensitiveString, String],
) -> (Int32, Int64) {
  let found = @async.all(
    files.map(file => {
      () => {
        @async.retry(
          ExponentialDelay(initial=200, factor=2, maximum=1000),
          max_retry=2,
          () => @async.with_timeout(15000, () => there(file.1)),
        ) catch {
          e if @async.is_being_cancelled() => raise e
          e => {
            note("ERROR", "\{file.0} can't be reached: \{e}")
            None
          }
        }
      }
    }),
    max_concurrent=16,
  )
  let ready = []
  let missing = StringBuilder()
  for i, file in files {
    match found[i] {
      Some((source, size)) => ready.push((file.0, source, size))
      None => missing.write_string("\{file.0}\r\n")
    }
  }
  let missing = missing.to_string()
  if missing != "" {
    let bytes = @utf8.encode(
      "These couldn't be found when this was made:\r\n\r\n\{missing}",
    )
    ready.push(("NOT INCLUDED.txt", Here(bytes), bytes.length().to_int64()))
  }
  guard @cloud.Zip::length(ready.map(f => (f.0, f.2))) is Some(length) else {
    conn
    ..send_response(413, "", extra_headers={
      "Content-Type": "text/plain; charset=utf-8",
    })
    .write_string("This is more than fits in a ZIP file.")
    return (413, 0)
  }
  headers["Content-Length"] = length.to_string()
  conn.send_response(200, "", extra_headers=headers)
  if head {
    return (200, 0)
  }
  let zip = @cloud.Zip::new()
  for file in ready {
    let (name, source, size) = file
    conn.write(zip.open(name))
    match source {
      Here(bytes) => {
        let mut at = 0
        pour(conn, zip, size, n => {
          at += n
          bytes[at - n:at].to_owned()
        })
      }
      File(path) => {
        let f = @fs.open(path, mode=ReadOnly)
        defer f.close()
        pour(conn, zip, size, n => f.read_exactly(n))
      }
      Address(url, _) => {
        let download : Download = { url, at: 0, client: None, }
        defer download.close()
        pour(conn, zip, size, n => download.next(n))
      }
    }
    conn.write(zip.close())
  }
  conn.write(zip.end())
  (200, length)
}

///|
/// Signs with the secret showcase has, by either name.
fn sealer() -> ((String) -> String)? {
  let secret = match env("SECRET_KEY_BASE") {
    Some(secret) => Some(secret)
    None => env("RAILS_MASTER_KEY")
  }
  guard secret is Some(secret) && secret != "" else { return None }
  let key = @cloud.hmac(@utf8.encode(secret), b"moon river's links")
  Some(text => {
    let out = StringBuilder::new()
    for byte in @cloud.hmac(key, @utf8.encode(text)) {
      out.write_string(byte.to_hex())
    }
    out.to_string()
  })
}
