# The DJ's solos, a dance's songs, and the emcee's page that plays them.
dances = ids('SELECT dance_id FROM heats h JOIN dances d ON d.id = h.dance_id WHERE number > 0 AND h.category <> \'Solo\' GROUP BY dance_id ORDER BY count(DISTINCT number) DESC, dance_id LIMIT 3')
one, two, three = dances
# Few events have a dance's songs. Two of these dances get some, dragged out of the order they were added in.
if two
  n = sql('SELECT ifnull(max("order"), 0), (SELECT ifnull(max(id), 0) FROM active_storage_blobs), (SELECT ifnull(max(id), 0) FROM songs) FROM songs').first.map(&:to_i)
  rows = [[one, 'Zz First', 3, 'The Band'], [one, 'Zz Second', 1, nil], [two, 'Zz "Third"', 2, nil], [one, 'Zz Fourth', 4, '']]
  rows.each_with_index do |(dance, title, order, artist), i|
    song, blob = n[2] + i + 1, n[1] + i + 1
    prepare "INSERT INTO songs (id, dance_id, title, \"order\", artist, created_at, updated_at) VALUES (#{song}, #{dance}, '#{title}', #{n[0] + order}, #{artist ? "'#{artist}'" : 'NULL'}, '2026-01-01', '2026-01-01')"
    next if i == 3 # which has no file
    prepare "INSERT INTO active_storage_blobs (id, key, filename, content_type, service_name, byte_size, created_at) VALUES (#{blob}, 'zzsong#{blob}', 'x.mp3', 'audio/mpeg', 'tigris', 5, '2026-01-01')"
    prepare "INSERT INTO active_storage_attachments (name, record_type, record_id, blob_id, created_at) VALUES ('song_file', 'Song', #{song}, #{blob}, '2026-01-01')"
  end
end
# Rails signs a song's address in the page; here the page asks for it when it's played.
song = [['/solos/\d+/song/\w+', 'SONG'], ['/songs/\d+/file', 'SONG'], ['http://showcase.test(/dances/\d+/upload-songs)', '\1'],
  # Nothing to play, for a song without a file.
  ['<audio[^>]*>\s*<source src= type=>\s*</audio>', '']]
# The copy to take away is a download, not something to prepare first and be told about.
playlist = song + [
  ['<li>Consider downloading[\s\S]*?</ol>\s*</li>', ''],
  ['data-controller="offline-playlist progressive-audio"[^>]*?data-progressive', 'data-controller="progressive-audio" data-progressive'],
  ['<div data-turbo-stream="true"[^>]*data-streams="offline_playlist[^>]*></div>|<div[^>]*offline_playlist_[^>]*display: none[^>]*></div>', ''],
  ['<button data-offline-playlist-target="button"[\s\S]*?</button>', ''], ['<a href="[^"]*djlist.zip"[\s\S]*?</a>', ''],
  ['<div data-offline-playlist-target="progress"[\s\S]*?</p>\s*</div>', '']]
get '/solos/djlist', mask: playlist

all = ids('SELECT DISTINCT dance_id FROM songs ORDER BY dance_id')
(dances + all.sample(4, random: rng)).uniq.each { |d| get "/dances/#{d}/songs", mask: song }
songs = ids('SELECT id FROM songs ORDER BY id')
mine = songs.last(4)
(mine + songs.sample(3, random: rng)).uniq.each { |s| get "/songs/#{s}/edit", mask: song }

judge = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id").first
if judge
  dances.first(2).each do |d|
    ids("SELECT DISTINCT number FROM heats WHERE dance_id = #{d} AND number > 0 AND category <> 'Solo' ORDER BY number").first(4).each { |h| get "/scores/#{judge}/heat/#{h}?style=emcee", mask: song }
  end
end

# After a change, back to the dance's songs, rather than to a page of the song's own.
if two
  save = ->(id, **fields) { post "/songs/#{id}", '_method' => 'patch', **fields.transform_keys { |k| "song[#{k}]" }, except: %w[redirect], mask: song }
  save.(mine[0], title: ' Zz Changed ', artist: 'Someone Else', dance_id: one)
  save.(mine[1], title: 'Zz Second', artist: '', dance_id: two)
  save.(mine[1], title: '', artist: '', dance_id: two)
  save.(mine[1], title: 'Zz "Third"', artist: '', dance_id: two)
  dances.first(2).each { |d| get "/dances/#{d}/songs", mask: song }
  # (Rails has a notice of this, but what's redrawn has no place for it.)
  drop = ->(from, to) { ask meth: 'POST', path: '/songs/drop', body: URI.encode_www_form(source: from, target: to, id: 'dancelist'), type: 'application/x-www-form-urlencoded', accept: 'text/vnd.turbo-stream.html', keep: true, except: %w[notice], mask: song }
  drop.(mine[0], mine[3])
  drop.(mine[3], mine[1])
  drop.(songs.first, mine[0]) if songs.length > 6
  post '/songs/drop', source: mine[2], target: mine[0]
  dances.first(2).each { |d| get "/dances/#{d}/songs", mask: song }
  post "/songs/#{mine[3]}", '_method' => 'delete'
  get "/dances/#{one}/songs", mask: song
end
get '/songs/99999999/edit'
