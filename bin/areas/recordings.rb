# Judges' recordings: the page for each heat, what's there already, deleting one, and the page for a student.
now = "'2026-01-01 00:00:00'"
prepare('UPDATE events SET judge_recordings = 1')
judges = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id")
if judges.any?
  judge = judges.sample(random: rng)
  prepare("INSERT INTO judges (person_id, sort, show_assignments, review_solos, present, ballroom, created_at, updated_at) SELECT #{judge}, 'back', 'first', 'All', 1, 'Both', #{now}, #{now} WHERE NOT EXISTS (SELECT 1 FROM judges WHERE person_id = #{judge})")
  prepare("UPDATE judges SET sort = '#{%w[back level].sample(random: rng)}', review_solos = '#{%w[All Even Odd None].sample(random: rng)}' WHERE person_id = #{judge}")
  settings = ids("SELECT id FROM judges WHERE person_id = #{judge}").first
  numbers = sql('SELECT DISTINCT number FROM heats WHERE number >= 1 ORDER BY number').map { |r| r[0].to_f }
  chosen = ([numbers.first, numbers.last] + numbers.sample(8, random: rng) + sql("SELECT DISTINCT number FROM heats WHERE number >= 1 AND category = 'Multi' ORDER BY number").map { |r| r[0].to_f }.sample(4, random: rng) +
    sql("SELECT DISTINCT number FROM heats WHERE number >= 1 AND category = 'Solo' ORDER BY number").map { |r| r[0].to_f }.sample(3, random: rng)).compact.uniq
  heats = chosen.any? ? ids("SELECT id FROM heats WHERE number IN (#{chosen.join(',')}) ORDER BY id").sample(20, random: rng) : []
  blob = ids('SELECT ifnull(max(id), 0) FROM active_storage_blobs').first
  # One of them has lost its sound.
  heats.each_with_index do |heat, i|
    prepare("DELETE FROM recordings WHERE judge_id = #{settings} AND heat_id = #{heat}; INSERT INTO recordings (judge_id, heat_id, created_at, updated_at) VALUES (#{settings}, #{heat}, #{now}, #{now})")
    next if i == 1
    prepare("INSERT INTO active_storage_blobs (id, key, filename, content_type, service_name, byte_size, created_at) VALUES (#{blob + 1 + i}, 'said#{i}', 'recording-#{i}.webm', '#{%w[audio/webm audio/mp4 video/mp4][i % 3]}', 'local', 9, #{now});
      INSERT INTO active_storage_attachments (name, record_type, record_id, blob_id, created_at) VALUES ('audio', 'Recording', (SELECT max(id) FROM recordings), #{blob + 1 + i}, #{now})")
  end

  # Where the sound is, which Rails signs.
  page = [['src="/recordings/\d+/audio[^"]*"', 'src="SONG"'], ['<link rel="stylesheet" href="/dictaphone.css">', '']]
  show = ->(path) { get path, mask: page }
  chosen.each do |n|
    at = "/recordings/#{judge}/heat/#{n == n.to_i ? n.to_i : n}"
    length = sql("SELECT heat_length, semi_finals FROM dances WHERE id = (SELECT dance_id FROM heats WHERE number = #{n} ORDER BY id LIMIT 1)").first
    show.(at)
    (1..length[0].to_i * (length[1].to_i + 1)).each { |slot| show.("#{at}/#{slot}") } if sql("SELECT 1 FROM heats WHERE number = #{n} AND category = 'Multi'").any?
  end
  show.("/recordings/#{judges.first}/heat/#{chosen.first.to_i}") if chosen.any?
  get "/recordings/99999999/heat/1"
  get "/scores/#{judge}/heatlist?style=recordings"
  get "/people/#{judge}"

  heard = [['src="/public/recordings/student/[^"]*"', 'src="SONG"'], ['student/[0-9][0-9a-f-]*"', 'student/TOKEN"'], ['(?m)<svg.*?</svg>', '']]
  students = heats.any? ? ids("SELECT DISTINCT p.id FROM people p JOIN entries e ON p.id IN (lead_id, follow_id) JOIN heats h ON h.entry_id = e.id WHERE h.id IN (#{heats.join(',')}) AND p.id > 0 ORDER BY p.id").sample(4, random: rng) : []
  students << ids("SELECT id FROM people WHERE type = 'Student' ORDER BY id DESC LIMIT 1").first
  key = OpenSSL::HMAC.digest('SHA256', 'compared', "moon river's links")
  link = ->(id, time = Time.now.to_i) { "/public/recordings/student/#{id}-#{time}-#{OpenSSL::HMAC.hexdigest('SHA256', key, "recordings #{File.basename(db, '.sqlite3')} #{id} #{time}")}" }
  students.compact.uniq.each { |id| get link.(id), mask: heard }
  get '/public/recordings/student/made-up', except: 'notice'

  recorded = ids("SELECT id FROM recordings WHERE judge_id = #{settings} ORDER BY id").first(2)
  ask meth: 'DELETE', path: "/recordings/#{recorded[0]}", accept: 'application/json', type: 'application/json', body: '', keep: true if recorded[0]
  ask meth: 'DELETE', path: '/recordings/99999999', accept: 'application/json', type: 'application/json', body: '', keep: true
  # Rails goes to a list of every recording, which nothing else links to.
  post "/recordings/#{recorded[1]}", _method: 'delete', except: 'redirect' if recorded[1]
  show.("/recordings/#{judge}/heat/#{chosen.first.to_i}") if chosen.any?
end
