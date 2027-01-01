// The pages that are the same for everyone: those about all the events, and the documentation. They only change when the index or
// the program does, so the front keeps them (front/worker.mjs), and asks here for one that it hasn't got as it is now.

///|
/// What the pages are made from, apart from an event.
async fn common_site(index : @db.Db, auth : @app.Auth?) -> @app.Site {
  let common = site("index", index, auth)
  {
    ..common,
    index: Some(index),
    maps: maps(),
    demo: if @fs.exists(DEMO) {
      Some("\{common.assets}/demo/")
    } else {
      None
    },
  }
}

///|
/// The files of a folder and of those in it, in order.
async fn files_in(folder : String) -> Array[String] {
  let found = []
  for name in @fs.readdir(folder, include_hidden=false, sort=true) {
    let path = "\{folder}/\{name}"
    if @fs.kind(path) is Directory {
      found.append(files_in(path))
    } else {
      found.push(path)
    }
  }
  found
}

///|
/// Something short that differs when any of these pages would: what they're made with, apart from the index.
async fn made_with(site : @app.Site) -> String {
  let all = Buffer()
  let put = (text : String) => {
    all.write_bytesview(@utf8.encode("\{text.length()} \{text}"))
  }
  put(BUILD)
  put(site.head)
  for name, map in site.maps {
    put(name)
    put(map)
  }
  let files = if @fs.exists("public/docs") {
    ["public/docs-head.html", ..files_in("public/docs")]
  } else {
    []
  }
  for file in files {
    put(file)
    put(@fs.read_file(file).text())
  }
  @cloud.hex(@cloud.sha256(all.to_bytes()))
}

///|
/// The same with what the index has for them, so that a password that's changed makes no difference.
fn pages_of(index : @db.Db, made_with : String) -> String raise {
  @cloud.hex(
    @cloud.sha256(@utf8.encode("\{made_with} \{@app.shown_of(index)}")),
  )[:16].to_owned()
}

///|
/// One of these pages, for the front.
async fn Decider::shared_page(
  self : Decider,
  request : @web.Request,
) -> @web.Response {
  let response = match documentation(self.common, request.path) {
    Some(response) => response
    None => self.common.handle(request, { user: None, here: false, }).response
  }
  response.with_header("X-Pages", self.pages)
}
