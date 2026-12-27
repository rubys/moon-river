# Dances: the list and its order, the form, how the entry form arranges them, who's in one, and trophies.
dances = ids('SELECT id FROM dances WHERE heat_length IS NULL AND "order" >= 0 ORDER BY "order"')
multis = ids('SELECT id FROM dances WHERE heat_length IS NOT NULL AND "order" >= 0 ORDER BY "order"')
hidden = ids('SELECT id FROM dances WHERE "order" < 0 ORDER BY id')
copied = ids('SELECT id FROM dances d WHERE heat_length IS NULL AND "order" >= 0 AND EXISTS (SELECT 1 FROM dances c WHERE c.name = d.name AND c."order" < 0) ORDER BY id')
second = ids('SELECT DISTINCT combo_dance_id FROM solos WHERE combo_dance_id IS NOT NULL ORDER BY 1')
limited = ids('SELECT id FROM dances WHERE "limit" IS NOT NULL ORDER BY id')
categories = ids('SELECT id FROM categories ORDER BY id')
# The confirmation is on the form there and here; Rails' button to remove one says so to the browser too.
# Someone's closed and open heats, if there are as many, are in no set order in Rails: then so are their places and stripes.
ties = { by: ['Total Entries', 'Person'], mask: [['bg-(white|gray-50) hover:bg-gray-(50|100)', 'striped'], ['(<td class="px-4 py-2 text-sm border-b text-center">)\s*\d+\s*', '\\1N']] }

look = lambda do |id|
  get "/dances/#{id}/edit"
  get "/dances/#{id}/heats", **ties
end
get '/dances'
get '/dances/new'
get '/dances/form'
get '/dances/trophies'
get '/dances/99999999/edit'
get '/dances/99999999/heats'
[*dances.sample(4, random: rng), *multis.sample(2, random: rng), *hidden.sample(3, random: rng), *copied.sample(2, random: rng), *second.sample(1, random: rng), *limited.sample(2, random: rng)].uniq.each(&look)

# What the form sends, from what's there.
fields = lambda do |id, **more|
  called, closed, open, solo, limit = sql("SELECT name, closed_category_id, open_category_id, solo_category_id, \"limit\" FROM dances WHERE id = #{id}").first
  { 'dance[name]' => called, 'dance[closed_category_id]' => closed, 'dance[open_category_id]' => open, 'dance[solo_category_id]' => solo, 'dance[limit]' => limit }.merge(more)
end
# (A limit that was left blank, when the form's shown again, is a value of "" there and none here.)
save = ->(id, **more) { post "/dances/#{id}", mask: [['(name="dance\[limit\]"[^>]*) value=""|value="" ([^>]*name="dance\[limit\]")', '\\1\\2']], **fields.(id, **more), '_method' => 'patch' }
chosen = [*dances.sample(3, random: rng), *copied.first(2)].uniq
if chosen.any?
  one, two = chosen
  save.(one)
  save.(one, 'dance[cost_override]' => '12.5', 'dance[limit]' => '2')
  get "/dances/#{one}/edit"
  get "/dances/#{one}/heats", **ties
  save.(one, 'dance[name]' => '  Fish & <Chips> "2" ', 'dance[solo_category_id]' => categories.last.to_s)
  get '/dances'
  get "/dances/#{one}/edit"
  save.(one, 'dance[name]' => ' ')
  save.(two, 'dance[name]' => 'Fish & <Chips> "2"') if two
  chosen.drop(1).each_with_index do |id, i|
    save.(id, 'dance[name]' => "Another #{i}", 'dance[cost_override]' => i.zero? ? '$1,234.567' : '0')
    save.(id, 'dance[name]' => "Another #{i}", 'dance[cost_override]' => '', 'dance[limit]' => '') if i.zero?
  end
  get '/dances'
  save.(99_999_999) if false
end
post '/dances/99999999', 'dance[name]' => 'Nobody', '_method' => 'patch'
post '/dances', 'dance[name]' => 'Zouk', 'dance[closed_category_id]' => categories.first.to_s, 'dance[open_category_id]' => '', 'dance[solo_category_id]' => '', 'dance[cost_override]' => '20'
post '/dances', 'dance[name]' => 'Zouk', 'dance[closed_category_id]' => categories.last.to_s
post '/dances', 'dance[name]' => ''
post '/dances'

# (The answer has the notice in it, there and here. A browser that's sent on instead isn't told, there either.)
# Dragging: down, up, to the ends, next to it, onto itself, and among the multi-dances.
drag = ->(from, to, accept: '*/*') { json '/dances/drop', source: from.to_s, target: to.to_s, id: '', shift: false, accept: accept, except: 'notice' }
if dances.length > 3
  drag.(dances[0], dances[-1])
  drag.(dances[-1], dances[1])
  drag.(dances[2], dances[3])
  drag.(dances[2], dances[2])
  drag.(dances[1], dances[0], accept: 'text/html')
  drag.(*dances.sample(2, random: rng))
end
drag.(multis[0], multis[-1]) if multis.length > 1
drag.(99_999_999, dances[0]) if dances.any?
get '/dances'

# The arrangement, as the script sends it.
json '/dances/form-update', dance: dances.each_with_index.to_h { |id, i| [id.to_s, { row: (i / 5 + 1).to_s, col: (i % 5 + 1).to_s }] } if dances.any?
get '/dances/form'
get "/dances/#{dances[0]}/edit" if dances.any?
json '/dances/form-update', dance: { '99999999' => { row: '1', col: '1' } }
post '/dances/form-update', 'columns' => '5', 'commit' => 'Reset'
get '/dances/form'

# Removing: one that's someone's second dance, one with copies, and others.
gone = [*second.first(2), *copied.last(1), *dances.sample(2, random: rng), *hidden.sample(1, random: rng)].uniq
gone.each { |id| post "/dances/#{id}", '_method' => 'delete' }
post '/dances/99999999', '_method' => 'delete'
get '/dances'
get '/dances/trophies'
get '/dances/new'
