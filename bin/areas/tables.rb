# Tables: the floor plans, the printed and public lists, one table's form, seating everybody, and moving people.
options = ids("SELECT id FROM billables WHERE type = 'Option' AND (id IN (SELECT option_id FROM person_options) OR id IN (SELECT option_id FROM package_includes)) ORDER BY (SELECT count(*) FROM tables WHERE option_id = billables.id) DESC, id")
event = sql('SELECT id FROM events').dig(0, 0)
# (Rails can't save an event whose counter has a picture of a kind it used to accept.)
picture = sql("SELECT b.content_type FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = blob_id WHERE record_type = 'Event' AND a.name = 'counter_art'").dig(0, 0)
wanted = [nil, *options.first(1), *options.drop(1).sample(1, random: rng)]
of = ->(option, path) { option ? "#{path}?option_id=#{option}" : path }
look = lambda do |option|
  get of.(option, '/tables')
  get of.(option, '/tables/arrange')
  get of.(option, '/tables/new')
  get of.(option, '/tables/qrcode')
  get of.(option, '/public/tables')
end
# (What's wrong with a form is said in the same box as on the others. A field left blank is a value of "" there and none here.)
said = { mask: [['font-medium rounded-md mt-3"', 'font-medium rounded-lg mt-3"'], ['<ul class="list-disc ml-6">', '<ul>'], ['(name="table\[(?:number|size)\]"[^>]*) value=""|value="" ([^>]*name="table\[(?:number|size)\]")', '\\1\\2']] }
lists = -> { get '/tables/list'; get '/tables/by_studio' }
wanted.each(&look)
lists.()
# Then with tables that are known, some of them without a place.
top = ids('SELECT coalesce(max(number), 0) FROM tables').first
place = ids('SELECT coalesce(max("row"), 0) FROM tables').first
made = wanted.each_with_index.to_h do |option, i|
  [option, (1..4).map { |n| 90_000 + 10 * i + n }]
end
made.each do |option, tables|
  tables.each_with_index do |id, n|
    prepare("INSERT INTO tables (id, number, size, locked, option_id, \"row\", col, created_at, updated_at) VALUES (#{id}, #{top + 1 + n * 2}, #{[3, 'NULL', 0, 5][n]}, #{n == 3 ? 1 : 0}, #{option || 'NULL'}, #{n == 2 ? 'NULL' : place + 2}, #{n == 2 ? 'NULL' : n * 2}, '2025-01-01', '2025-01-01')")
  end
end
get '/public/tables?q=ann'
get '/tables?option_id=99999999'
get '/tables/99999999/edit'
get '/tables/99999999'
package = ids("SELECT id FROM billables WHERE type <> 'Option' ORDER BY id").first
get "/tables?option_id=#{package}" if package

# One table and one studio at a time, as they are. (Rails has no order for two tables without a place.)
studios = ids('SELECT id FROM studios WHERE id <> 0 ORDER BY id')
crowded = ids('SELECT studio_id FROM people WHERE studio_id <> 0 GROUP BY 1 ORDER BY count(*) DESC, 1').first(2)
paired = ids('SELECT studio1_id FROM studio_pairs ORDER BY id').first(1)
wanted.each do |option|
  tables = ids("SELECT id FROM tables WHERE option_id IS #{option || 'NULL'} ORDER BY number, id")
  (tables.sample(2, random: rng) + made[option].first(1)).uniq.each do |id|
    get "/tables/#{id}"
    get "/tables/#{id}/edit"
    number, size, locked = sql("SELECT number, size, coalesce(locked, 0) FROM tables WHERE id = #{id}").first
    post "/tables/#{id}", 'table[number]' => number, 'table[size]' => size, 'table[locked]' => locked, '_method' => 'patch'
  end
  (crowded + studios.sample(1, random: rng)).each { |id| get of.(option, "/tables/studio/#{id}") }
end

# Changing them: numbers that others have, here or among other options' tables, more people than fit, and what's refused.
made.each do |option, (one, two, three, four)|
  change = ->(id, more = {}, **fields) { post "/tables/#{id}", **more, **fields.to_h { |k, v| ["table[#{k}]", v] }, '_method' => 'patch' }
  whose = [*paired, *crowded, 0].uniq
  change.(one, number: top + 3, size: 4)
  change.(two, number: top + 900, size: 2, studio_id: whose[0], create_additional_tables: 1)
  change.(one, number: top + 3, size: 6, studio_id: whose[1], create_additional_tables: 0)
  change.(three, number: 1, size: '', locked: 1, studio_id: whose.last, create_additional_tables: 1)
  change.(four, said, number: '', size: 9)
  [one, two, three].each { |id| get "/tables/#{id}/edit" }
  get of.(option, '/tables')
  get of.(option, '/public/tables')
  crowded.each { |id| get of.(option, "/tables/studio/#{id}") }
  who = ids(option ? "SELECT DISTINCT p.id FROM people p JOIN billables b ON b.id = #{option} WHERE p.id <> 0 AND (p.id IN (SELECT person_id FROM person_options WHERE option_id = b.id) OR p.package_id IN (SELECT package_id FROM package_includes WHERE option_id = b.id)) ORDER BY p.id" : 'SELECT id FROM people WHERE id <> 0 ORDER BY id')
  a, b, c = who.sample(3, random: rng)
  move = ->(from, to) { json of.(option, '/tables/move-person'), source: "person-#{from}", target: to, id: 'studio-tables', shift: false }
  [[a, "table-#{one}"], [b, "person-#{a}"], [c, "table-#{four}"], [a, "table-#{four}"], [c, "table-#{three}"]].each { |from, to| move.(from, to) if from }
  # (Said in plain text, which Rails calls HTML.)
  post of.(option, '/tables/move-person'), except: ['content type'], 'source' => "person-#{a}", 'target' => "table-#{one}" if a
  json of.(option, '/tables/update-positions'), table: { one => { row: '30', col: '1' }, two => { row: '30', col: '2' }, three => { row: '31', col: '8' }, four => { row: '30', col: '3' } }
  get of.(option, '/tables/arrange')
  lists.()
  post of.(option, '/tables/renumber'), '_method' => 'patch'
  post "/tables/#{two}", '_method' => 'delete'
  get of.(option, '/tables')
  lists.()
end

# How many they seat, then seating everybody, some of it around tables that are locked.
people = ->(option) { option ? ids("SELECT DISTINCT p.id FROM people p JOIN billables b ON b.id = #{option} WHERE p.id <> 0 AND (p.id IN (SELECT person_id FROM person_options WHERE option_id = b.id) OR p.package_id IN (SELECT package_id FROM package_includes WHERE option_id = b.id)) ORDER BY p.id") : ids("SELECT id FROM people WHERE id <> 0 ORDER BY id") }
wanted.each_with_index do |option, i|
  size = [8, 10, 6, 12, 4][(rng.seed + i) % 5]
  if option
    post "/billables/#{option}", except: %w[redirect], 'billable[table_size]' => size, '_method' => 'patch'
  elsif picture != 'image/vnd.adobe.photoshop'
    post "/event/#{event}", 'event[table_size]' => size, '_method' => 'patch'
  end
  first, second = rng.rand(2) == 0 ? %w[assign pack] : %w[pack assign]
  post of.(option, "/tables/#{first}")
  look.(option)
  who = people.(option)
  next if who.empty?
  a, b, c = who.sample(3, random: rng)
  moves = ->(from, to) { json of.(option, '/tables/move-person'), source: "person-#{from}", target: to, id: 'studio-tables', shift: false }
  moves.(a, "person-#{b}") if b
  moves.(c, "person-#{a}") if c
  json of.(option, '/tables/move-person'), source: 'table-1', target: 'table-2', id: 'studio-tables', shift: false
  post of.(option, '/tables/move-person'), 'source' => "person-#{a}", 'target' => 'table-99999999'
  # New tables: one by hand, one with a studio's people, and as many as a studio and its pairs need.
  own = option ? { 'table[option_id]' => option } : {}
  post '/tables', **own, 'table[number]' => 901, 'table[size]' => 7, 'table[locked]' => 1
  post '/tables', **own, 'table[number]' => 901, 'table[size]' => '', **said
  post '/tables', **own, 'table[number]' => '', 'table[size]' => 3, **said
  get of.(option, '/tables')
  lists.() if i.zero?
  post of.(option, "/tables/#{second}")
  look.(option)
  post of.(option, '/tables/renumber'), '_method' => 'patch'
  get of.(option, '/tables/arrange')
  crowded.each { |id| get of.(option, "/tables/studio/#{id}") }
  post of.(option, '/tables/update-positions'), 'commit' => 'Reset'
  post of.(option, '/tables/reset'), '_method' => 'delete'
  get of.(option, '/tables')
  [*paired, *crowded].uniq.first(2).each_with_index do |studio, n|
    post '/tables', **own, 'table[number]' => 100 + n, 'table[size]' => [nil, 3][n], 'table[studio_id]' => studio, 'table[create_additional_tables]' => 1 - n
    get of.(option, '/tables/new')
  end
  look.(option)
  crowded.each { |id| get of.(option, "/tables/studio/#{id}") }
  post of.(option, '/tables/update-positions'), 'commit' => 'Reset'
end
lists.()

