///|
/// The stand-in judge's server, for test/offline.mjs: PORT DATABASE.
async fn main {
  let args = @env.args()
  let port = args[args.length() - 2]
  let store : @scoring.Store = { db: @native.open(args[args.length() - 1]), }
  store.create_schema()
  store.exec(
    "INSERT INTO judges (person_id) SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM judges)",
    [],
  )
  let pages : @standin.Pages = { store, place: "server", }
  let server = @http.Server(
    @socket.Addr::parse("127.0.0.1:\{port}"),
    reuse_addr=true,
  )
  server.run_forever(allow_failure=true) <| ((request, body, conn) => {
    let file = match request.path {
      "/sw.js"
      | "/web/page.js"
      | "/web/offline.js"
      | "/web/sqlite3.mjs"
      | "/web/sqlite3-build.mjs" =>
        Some(
          (
            "text/javascript",
            "offline/web/\{request.path.split("/").last().unwrap_or("")}",
          ),
        )
      "/web/sqlite3.wasm" =>
        Some(("application/wasm", "offline/web/sqlite3.wasm"))
      _ => None
    }
    match file {
      Some((kind, path)) => {
        let f = @fs.open(path, mode=ReadOnly)
        defer f.close()
        conn
        ..send_response(200, "OK", extra_headers={ "Content-Type": kind })
        ..write_reader(f)
        .end_response()
      }
      None => {
        let r = pages.handle(
          if request.meth is Post {
            "POST"
          } else {
            "GET"
          },
          request.path,
          body.read_all().text(),
        )
        let headers : Map[@http.CaseInsensitiveString, String] = Map([])
        for h in r.headers {
          headers[h.0] = h.1
        }
        conn
        ..send_response(r.status, "OK", extra_headers=headers)
        ..write_string(r.body)
        .end_response()
      }
    }
  })
}
