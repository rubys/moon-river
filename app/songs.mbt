// The songs a dance is danced to, which its heats take in turn.

///|
priv struct ListedSong {
  song : @rows.Song
  /// What kind of file it has, if any.
  kind : String?
}

///|
fn Site::songs_of(self : Site, dance : Int64) -> Array[ListedSong] raise {
  let songs : Array[@rows.Song] = @rows.select(
    self.db,
    "WHERE dance_id = ? ORDER BY \"order\", id",
    [Integer(dance)],
  )
  songs.map(song => {
    song,
    kind: self
    .file_of("Song", song.id)
    .map(f => f.content_type.unwrap_or("application/octet-stream")),
  })
}

///|
fn any_artists(songs : Array[ListedSong]) -> Bool {
  songs.iter().any(s => !blank(s.song.artist))
}

///|
fn Site::dance_songs(self : Site, page : Page, id : Int64) -> Page raise {
  let dance : @rows.Dance = find(self.db, id)
  let heats = self.db.count(
    "SELECT count(DISTINCT number) FROM heats WHERE dance_id = ?",
    [Integer(id)],
  )
  page.showing(dance_songs(self, page, dance, heats, self.songs_of(id)))
}

///|
/// What a song is called until someone says: its file's name.
fn title_of(filename : String) -> String {
  let name = filename
    .split("/")
    .last()
    .unwrap_or("")
    .split("\\")
    .last()
    .unwrap_or("")
    .to_owned()
  let title = match name.rev_find(".") {
    Some(at) if at > 0 &&
      name[at + 1:]
      .iter()
      .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_')) =>
      name[:at].to_owned()
    _ => name
  }
  @web.strip(title)
}

///|
/// Adds songs to a dance. One with the name of a song that's there already isn't added again.
fn Site::upload_songs(
  self : Site,
  id : Int64,
  files : Array[@web.Upload],
) -> Answer raise {
  let dance : @rows.Dance = find(self.db, id)
  let present = []
  let keep = self.db.transaction(() => {
    let keep = []
    let mut order = self.db
      .value("SELECT max(\"order\") FROM songs", [])
      .int()
      .unwrap_or(0)
    for file in files {
      let title = title_of(file.filename)
      if self.has_song(id, title, 0) {
        present.push(title)
        continue
      }
      order += 1
      let song : @rows.Song = @rows.Row::blank()
      let song = @rows.insert(self.db, {
        ..song,
        dance_id: dance.id,
        order: Some(order),
        title: Some(title),
      })
      keep.push(self.attach("Song", song, file))
    }
    keep
  })
  let n = keep.length()
  let already = if present.is_empty() {
    ""
  } else {
    " Already there: \{present.join(", ")}."
  }
  let answer = self.redirect(
    self.dance_songs_path(id),
    notice="\{n} \{if n == 1 { "song" } else { "songs" }} successfully uploaded.\{already}",
  )
  { ..answer, response: { ..answer.response, keep, }, }
}

///|
/// Whether the dance has a song of this name, other than `but`.
fn Site::has_song(
  self : Site,
  dance : Int64,
  title : String,
  but : Int64,
) -> Bool raise {
  self.db.count(
    "SELECT count(*) FROM songs WHERE dance_id = ? AND title = ? AND id <> ?",
    [Integer(dance), Text(title), Integer(but)],
  ) >
  0
}

///|
/// Moves a song to another's place, as when it's dragged there. Places are shared with every other
/// dance's songs, but those stay in order.
fn Site::song_drop(self : Site, request : @web.Request) -> Answer raise {
  let id = name => request.params.get(name).bind(@web.cast_int).unwrap_or(-1)
  let source : @rows.Song = find(self.db, id("source"))
  let target : @rows.Song = find(self.db, id("target"))
  let (from, to) = (source.order.unwrap_or(0), target.order.unwrap_or(0))
  self.db.transaction(() => {
    let between : Array[@rows.Song] = @rows.select(
      self.db,
      "WHERE \"order\" BETWEEN ? AND ? ORDER BY \"order\"",
      [Integer(@cmp.minimum(from, to)), Integer(@cmp.maximum(from, to))],
    )
    let n = between.length()
    let places = between.map(s => s.order)
    for i, song in between {
      let place = if from > to { (i + 1) % n } else { (i + n - 1) % n }
      ignore(
        @rows.update(self.db, song, { ..song, order: places[place], }),
      )
    }
  })
  let notice = "\{source.title.unwrap_or("")} was successfully moved."
  if request.header("accept").unwrap_or("").has_prefix("text/html") {
    return self.redirect(self.dance_songs_path(source.dance_id), notice~)
  }
  let update = {
    stream: "",
    action: "replace",
    target: "dancelist",
    content: songs_list(self, self.songs_of(source.dance_id), "none"),
  }
  { response: update.response(), broadcasts: [], }
}

///|
priv struct SongForm {
  form : @web.Form
  song : @rows.Song
  /// The dance it's saved with, to go back to.
  dance : Int64
  kind : String?
  dances : Array[(String, String)]
}

///|
fn Site::song_form(
  self : Site,
  song : @rows.Song,
  dance : Int64,
  errors? : Array[@web.FieldError] = [],
) -> SongForm raise {
  {
    form: { model: "song", errors, },
    song,
    dance,
    kind: self.file_of("Song", song.id).bind(f => f.content_type),
    dances: self.menu("SELECT id, name FROM dances ORDER BY name, id", []),
  }
}

///|
fn Site::song_edit(self : Site, page : Page, id : Int64) -> Page raise {
  let song : @rows.Song = find(self.db, id)
  page.showing(song_edit(self, self.song_form(song, song.dance_id)))
}

///|
fn Site::song_update(
  self : Site,
  page : Page,
  id : Int64,
  form : @web.Fields,
) -> Answer raise {
  let was : @rows.Song = find(self.db, id)
  let song = {
    ..was,
    dance_id: form.int("dance_id").unwrap_or(None).unwrap_or(was.dance_id),
    title: match form.text("title") {
      Some(typed) => Some(@web.strip(typed))
      None => was.title
    },
    artist: match form.text("artist") {
      Some(typed) => Some(typed)
      None => was.artist
    },
  }
  let _ : @rows.Dance = find(self.db, song.dance_id)
  let title = song.title.unwrap_or("")
  let errors : Array[@web.FieldError] = if @web.is_blank(title) {
    [{ field: "title", message: "can't be blank", }]
  } else if self.has_song(song.dance_id, title, id) {
    [{ field: "title", message: "has already been taken", }]
  } else {
    []
  }
  if !errors.is_empty() {
    let form = self.song_form(song, was.dance_id, errors~)
    return page.showing(song_edit(self, form)).answer(self, status=422)
  }
  ignore(self.db.transaction(() => @rows.update(self.db, was, song)))
  self.redirect(
    self.dance_songs_path(song.dance_id),
    notice="Song was successfully updated.",
  )
}

///|
fn Site::song_destroy(self : Site, id : Int64) -> Answer raise {
  let song : @rows.Song = find(self.db, id)
  self.db.transaction(() => {
    self.forget_file("Song", id)
    ignore(destroy(self.db, "songs", [id]))
  })
  self.redirect(
    self.dance_songs_path(song.dance_id),
    status=303,
    notice="Song was successfully destroyed.",
  )
}
