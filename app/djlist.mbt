// The DJ's list of solos with their songs, and a copy of it to take where there's no network.

///|
/// The solos to be danced, in order, and the files they're danced to.
priv struct Playlist {
  solos : Array[Couple]
  list : SolosList
  files : Map[Int64, @rows.ActiveStorageBlob]
}

///|
fn Site::playlist(self : Site) -> Playlist raise {
  let groups = self.solo_groups()
  let solos = groups
    .iter()
    .flat_map(g => g.solos.iter())
    .filter(c => c.number() > 0)
    .to_array()
  solos.stable_sort_by((a, b) => a.number().compare(b.number()))
  let files = Map([])
  for c in solos {
    if c.solo is Some(solo) && self.song_file(solo.id) is Some(blob) {
      files[solo.id] = blob
    }
  }
  { solos, list: self.solos_list([]), files, }
}

///|
/// A solo's professionals or students on one side of the floor, as the DJ's list has them.
fn Couple::on_side(self : Couple, side : Int32) -> Array[@rows.Person] {
  let all = [if side == 0 { self.lead } else { self.follow }]
  for i, dancer in self.formation {
    if i % 2 == side && dancer.0.on_floor {
      all.push(dancer.1)
    }
  }
  all
}

///|
fn Site::djlist(self : Site, page : Page) -> Page raise {
  page.showing(djlist_page(self, page, self.playlist()))
}

///|
/// The same page on showcase's other hosts, for when this one can't be reached: each one's name, address
/// and what it is.
fn Site::other_hosts(self : Site) -> Array[(String, String, String)] {
  let path = self.root.strip_prefix("/showcase").unwrap_or(self.root)
  // A server of only one event isn't told where the others are.
  let path = if self.root == self.assets {
    "\{path}/\{self.name.replace(old="-", new="/")}"
  } else {
    path.to_owned()
  }
  let me = self.host
    .map(h => h.split(".").next().unwrap_or("").to_owned())
    .unwrap_or("")
  let hosts = []
  if self.region is None {
    hosts.push(
      ("fly.io", "https://smooth.fly.dev/showcase", "Primary cloud host"),
    )
  }
  if me != "hetzner" {
    hosts.push(("hetzner", "https://showcase.party", "Backup cloud host"))
  }
  if me != "rubix" {
    hosts.push(
      ("rubix", "https://rubix.intertwingly.net/showcase", "Sam's attic"),
    )
  }
  hosts.map(h => (h.0, "\{h.1}\{path}/solos/djlist", h.2))
}

///|
/// What to call a song's file, so that they sort as they'll be danced and a DJ's own program can play them.
fn song_name(number : Double, filename : String) -> String {
  let safe = filename
    .iter()
    .fold(init=StringBuilder(), (out, c) => {
      out.write_char(
        // What Windows won't have in a name.
        if c < ' ' ||
          c is ('/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') {
          '_'
        } else {
          c
        },
      )
      out
    })
  let whole = number_text(number)
  let digits = whole.split(".").next().unwrap_or("").length()
  "Heat \{"0".repeat(@cmp.maximum(0, 3 - digits))}\{whole} - \{safe}"
}

///|
/// The list and its songs, as files that a browser can play from a folder.
fn Site::djlist_zip(self : Site) -> Answer raise {
  let playlist = self.playlist()
  let event = self.event().name
  let songs : Map[Int64, String] = Map([])
  let files : Array[(String, @web.Source)] = []
  let taken : Map[String, Unit] = Map([])
  for c in playlist.solos {
    guard c.solo is Some(solo) && playlist.files.get(solo.id) is Some(blob) else {
      continue
    }
    guard self.source(blob) is Some(source) else { continue }
    let mut name = song_name(c.number(), blob.filename)
    // Two solos at once may have songs called the same.
    while taken.contains(name.to_lower()) {
      name = "+\{name}"
    }
    taken[name.to_lower()] = ()
    songs[solo.id] = name
    files.push(("DJ Playlist/songs/\{name}", source))
  }
  let today = self.db.value("SELECT date('now', 'localtime')", []).text()
  let on = today.unwrap_or("")
  let page = djlist_offline(event, playlist, songs, on).text()
  let about =
    $|DJ Playlist - Offline Version
    $|==============================
    $|
    $|The solos of \{event}, with their songs, as they were on \{on}.
    $|
    $|1. Extract this ZIP file to a folder on your computer. The songs won't play from inside it.
    $|2. Open 'dj-playlist.html' in that folder in your web browser: Safari, Chrome, Firefox or Edge.
    $|
    $|The songs are in the 'songs' folder, named by heat, so any other player can play them too.
    $|Keep that folder next to dj-playlist.html.
    $|
  {
    response: @web.Response::zip(
      "dj-playlist \{self.name}.zip",
      [
        ("DJ Playlist/README.txt", Here(@utf8.encode(about))),
        ("DJ Playlist/dj-playlist.html", Here(@utf8.encode(page))),
        ..files,
      ],
    ),
    broadcasts: [],
  }
}

///|
/// The studio a solo is for.
fn Playlist::studio(self : Playlist, c : Couple) -> (Int64, String) {
  let id = c.entry.studio_id.unwrap_or(c.studio.map(s => s.id).unwrap_or(0))
  (id, self.list.studios.get(id).unwrap_or(""))
}
