// Songs and other files that were sent, as Active Storage keeps them: on this machine's disk at first, and
// then in the cloud.

///|
/// A record's file: its song, unless it's another it has by `name`.
fn Site::file_of(
  self : Site,
  record_type : String,
  id : Int64,
  name~ : String = "song_file",
) -> @rows.ActiveStorageBlob? raise {
  @rows.first(
    self.db,
    "WHERE id = (SELECT blob_id FROM active_storage_attachments WHERE record_type = ? AND name = ? AND record_id = ? ORDER BY id LIMIT 1)",
    [Text(record_type), Text(name), Integer(id)],
  )
}

///|
/// Where Active Storage keeps a file, by its key.
fn stored(storage : String, key : String) -> String? {
  if key.length() > 4 && key.iter().all(c => c is ('a'..<='z' | '0'..<='9')) {
    Some("\{storage}/\{key[:2]}/\{key[2:4]}/\{key}")
  } else {
    None
  }
}

///|
/// Where to get a file, if there's any way to from here.
fn Site::source(self : Site, blob : @rows.ActiveStorageBlob) -> @web.Source? {
  if self.cloud is Some(sign) && blob.service_name != "local" {
    return Some(Address(sign("GET", blob.key), blob.byte_size))
  }
  self.storage.bind(s => stored(s, blob.key)).map(file => File(file))
}

///|
/// Sends the browser to a file in the cloud. The address is only good for a while, so it's not to be
/// kept: a page that's been open all day asks here again, and is given another.
fn elsewhere(address : String) -> Answer {
  {
    response: @web.Response::redirect(address).with_header(
      "Cache-Control", "no-store",
    ),
    broadcasts: [],
  }
}

///|
/// A song, for a page to play.
fn Site::play(self : Site, blob : @rows.ActiveStorageBlob) -> Answer raise {
  match self.source(blob) {
    Some(Address(address, _)) => elsewhere(address)
    Some(File(file)) =>
      {
        response: @web.Response::file(
          file,
          match blob.content_type {
            // What a browser would run is only ever a download.
            Some(kind) if kind.has_prefix("audio/") || kind.has_prefix("video/") =>
              kind
            _ => "application/octet-stream"
          },
        ).with_header(
          "Content-Disposition",
          "inline; filename*=UTF-8''\{@web.percent(blob.filename)}",
        ),
        broadcasts: [],
      }
    _ => raise NotFound
  }
}

///|
/// Makes a file that was sent a record's song, or what else it has by `name`. Returns where to write it once that's saved.
fn Site::attach(
  self : Site,
  record_type : String,
  id : Int64,
  file : @web.Upload,
  name~ : String = "song_file",
) -> (String, Bytes) raise {
  guard self.storage is Some(storage) else {
    raise Invalid("Files can't be kept here: RAILS_STORAGE isn't set.")
  }
  let key = (self.new_key)()
  guard stored(storage, key) is Some(path) else {
    raise Invalid("The file can't be kept.")
  }
  let blob : @rows.ActiveStorageBlob = @rows.Row::blank()
  let blob_id = @rows.insert(self.db, {
    ..blob,
    key,
    filename: file.filename,
    content_type: Some(file.content_type),
    byte_size: file.data.length().to_int64(),
    checksum: Some(@base64.encode(@web.md5(file.data))),
    metadata: Some("{\"identified\":true}"),
    // Until the server has sent it to the cloud, if it does.
    service_name: "local",
  })
  // As in Rails, the song that was there before stays in storage.
  self.forget_file(record_type, id, name~)
  let attachment : @rows.ActiveStorageAttachment = @rows.Row::blank()
  ignore(
    @rows.insert(self.db, {
      ..attachment,
      name,
      record_type,
      record_id: id,
      blob_id,
    }),
  )
  (path, file.data)
}

///|
/// A record no longer has a song. The file stays, since another copy of the event may still want it.
fn Site::forget_file(
  self : Site,
  record_type : String,
  id : Int64,
  name~ : String = "song_file",
) -> Unit raise {
  self.db.exec(
    "DELETE FROM active_storage_attachments WHERE record_type = ? AND name = ? AND record_id = ?",
    [Text(record_type), Text(name), Integer(id)],
  )
}

///|
/// A file on this machine that's yet to go to the cloud.
pub(all) struct Unsent {
  blob : Int64
  path : String
  key : String
  kind : String
}

///|
/// Those, for the server to send.
pub fn Site::unsent(self : Site) -> Array[Unsent] raise {
  guard self.storage is Some(storage) else { return [] }
  let blobs : Array[@rows.ActiveStorageBlob] = @rows.select(
    self.db,
    "WHERE service_name = 'local' AND id IN (SELECT blob_id FROM active_storage_attachments) ORDER BY id",
    [],
  )
  blobs.filter_map(b => {
    stored(storage, b.key).map(path => {
      blob: b.id,
      path,
      key: b.key,
      kind: b.content_type.unwrap_or("application/octet-stream"),
    })
  })
}

///|
/// It's there now. (The service's name in showcase's config/storage.yml.)
pub fn Site::sent(self : Site, file : Unsent) -> Unit raise {
  self.db.exec(
    "UPDATE active_storage_blobs SET service_name = 'tigris' WHERE id = ?",
    [Integer(file.blob)],
  )
}
