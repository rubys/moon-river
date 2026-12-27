# Multi-dances: the form, the lists of entries, and splitting a competition by couple type, level and age.
multis = ids('SELECT id FROM dances WHERE heat_length IS NOT NULL AND "order" >= 0 ORDER BY id')
# Heats that are the same for the order of the list are in no set order in Rails.
sure = [[' data-turbo-confirm="This will remove all[^"]*"', '']]
rows = { by: [], mask: sure }
# (The form has an id here, and its button no name.)
plain = [[' id="multi-form"', ''], [' name="commit"', ''], [' data-disable-with="[^"]*"', '']]
ranked = { by: %w[level age], mask: sure }
split = ids('SELECT id FROM dances WHERE "order" >= 0 AND name IN (SELECT name FROM dances WHERE id IN (SELECT dance_id FROM multi_levels)) ORDER BY id')
numbered = ids('SELECT DISTINCT parent_id FROM multis WHERE slot > 1 ORDER BY 1')
copied = ids('SELECT DISTINCT parent_id FROM multis JOIN dances d ON d.id = dance_id WHERE d."order" < 0 ORDER BY 1')
some = (multis.sample(4, random: rng) + split.sample(4, random: rng) + (numbered & multis).sample(2, random: rng) + (copied & multis).sample(2, random: rng)).uniq

get '/multis/new', mask: plain
get '/multis/99999999/edit'
some.each { |id| get "/multis/#{id}/edit", mask: plain }

# The lists: of everything, of one dance, and each filter and order.
levels = ids('SELECT DISTINCT level_id FROM entries ORDER BY 1').sample(2, random: rng)
ages = ids('SELECT DISTINCT age_id FROM entries ORDER BY 1').sample(2, random: rng)
single = ids('SELECT dance_id FROM heats GROUP BY 1 ORDER BY count(*), 1').last(2)
get '/entries?dance=99999999', **rows
levels.each { |level| get "/entries?level=#{level}&age=&couple=&dance=", **rows }
ages.each { |age| get "/entries?level=#{levels[0]}&age=#{age}&couple=&dance=", **rows }
['Pro-Am', 'Amateur Couple', 'Professional'].each { |kind| get "/entries?#{URI.encode_www_form(couple: kind, level: levels[0], dance: '')}", **rows }
single.each { |id| get "/dances/#{id}/entries", **rows }
(some + split).uniq.each { |id| get "/dances/#{id}/entries", **ranked }
%w[lead follow level age dance].each do |sort|
  get "/entries?dance=#{single[0]}&sort=#{sort}", by: [sort], mask: sure
  get "/entries?dance=#{some[-1]}&sort=#{sort}", by: (split.include?(some[-1]) ? %w[level age] : [sort]), mask: sure if some.any?
end
get "/entries?level=#{levels[0]}&sort=dance", by: ['dance'], mask: sure

# Splitting: a few ways round for each, as the page offers them. It's worked out here from what's there now, so later
# steps may ask for what Rails has just refused, or for a part that's gone.
most = ids('SELECT dance_id FROM heats h JOIN dances d ON d.id = dance_id WHERE d.heat_length > 0 AND d."order" >= 0 GROUP BY 1 HAVING count(DISTINCT entry_id) > 3 ORDER BY count(*) DESC, 1')
whole = (most - split).first(12)
# The first has more than one level, so its parts have ids known here.
levelled = whole.find { |id| ids("SELECT DISTINCT level_id FROM entries WHERE id IN (SELECT entry_id FROM heats WHERE dance_id = #{id})").length > 1 }
whole = [levelled, *(whole - [levelled])] if levelled
next_id = [*ids('SELECT max(id) FROM multi_levels'), *ids("SELECT seq FROM sqlite_sequence WHERE name = 'multi_levels'")].max || 0
range = lambda do |id, column|
  ids("SELECT DISTINCT #{column} FROM entries WHERE id IN (SELECT entry_id FROM heats WHERE dance_id IN (SELECT id FROM dances WHERE name = (SELECT name FROM dances WHERE id = #{id}))) ORDER BY 1")
end
change = ->(id, part, **more) { post '/entries/split_multi', 'dance' => id, 'couple' => '', 'level' => '', 'age' => '', 'sort' => '', **(part ? { 'multi_level_id' => part } : { 'dance_id' => id }), **more }
whole.each_with_index do |id, i|
  low, old = range.(id, 'level_id'), range.(id, 'age_id')
  case i % 6
  when 0 then change.(id, nil, 'stop_level' => low[[low.length / 2 - 1, 0].max])
  when 1 then change.(id, nil, 'stop_age' => old[old.length / 2 - 1])
  when 2 then change.(id, nil, 'couple_split' => 'amateur_lead_follow')
  when 3 then change.(id, nil, 'couple_split' => 'pro_am_vs_amateur')
  when 4 then change.(id, nil, 'stop_level' => low[0])
  when 5 then change.(id, nil, 'stop_age' => old[0])
  end
  get "/dances/#{id}/entries", **ranked
end
# Whichever parts there are by now: those before, and the first few new ones.
parts = sql('SELECT l.id, w.id, l.start_level, l.stop_level, l.start_age, l.stop_age, l.couple_type FROM multi_levels l JOIN dances d ON d.id = l.dance_id JOIN dances w ON w.name = d.name AND w."order" >= 0 ORDER BY l.id')
parts.sample(14, random: rng).each do |part, id, start, stop, young, old, kind|
  id = id.to_i
  low, years = range.(id, 'level_id'), range.(id, 'age_id')
  ways = []
  ways << { 'stop_level' => low.select { |l| l >= start.to_i }.sample(random: rng) } if low.any? { |l| l >= start.to_i }
  ways << { 'stop_age' => years.select { |a| young == '' || a >= young.to_i }.sample(random: rng) } if years.any? { |a| young == '' || a >= young.to_i }
  ways << { 'couple_split' => kind == '' ? %w[pro_am_vs_amateur amateur_lead_follow].sample(random: rng) : '' }
  ways << { 'name' => "Part #{part}" }
  change.(id, part, **ways.sample(random: rng))
  get "/dances/#{id}/entries", **ranked
end
# (New parts have the next ids, and the first of these is split in two by level.)
if (id = levelled)
  low, old = range.(id, 'level_id'), range.(id, 'age_id')
  one, two = next_id + 1, next_id + 2
  change.(id, one, 'stop_age' => old[0])
  change.(id, two, 'couple_split' => 'pro_am_vs_amateur')
  get "/dances/#{id}/entries", **ranked
  change.(id, two, 'couple_split' => '')
  change.(id, one, 'stop_level' => low[-1])
  get "/dances/#{id}/entries", **ranked
end
change.(whole[0], 99_999_999, 'stop_level' => 1) if whole[0]
split.sample(2, random: rng).each { |id| post "/entries/reset_splits?dance=#{id}"; get "/dances/#{id}/entries", **ranked }

# The form.
dances = sql('SELECT name FROM dances WHERE heat_length IS NULL AND "order" >= 0 ORDER BY "order"').flatten
category = ids('SELECT id FROM categories ORDER BY id').first
chosen = ->(id) { sql("SELECT d.name, m.slot FROM multis m JOIN dances d ON d.id = dance_id WHERE parent_id = #{id} ORDER BY m.id").to_h }
form = lambda do |id, **more|
  called, length, place, cost, semi = sql("SELECT name, heat_length, multi_category_id, cost_override, semi_finals FROM dances WHERE id = #{id}").first
  { '_method' => 'patch', 'dance[name]' => called, 'dance[heat_length]' => length, 'dance[multi_category_id]' => place, 'dance[cost_override]' => cost.to_f.zero? ? '' : cost, 'dance[semi_finals]' => semi == '' ? '0' : semi,
    **dances.to_h { |d| ["dance[multi][#{d}]", chosen.(id)[d] || '0'] } }.merge(more)
end
some.each { |id| post "/multis/#{id}", mask: plain, **form.(id) }
some.each_with_index do |id, i|
  case i % 5
  when 0 then post "/multis/#{id}", mask: plain, **form.(id, 'dance[name]' => "Changed #{id}", 'dance[cost_override]' => '12.5', 'dance[heat_length]' => '5')
  when 1 then post "/multis/#{id}", mask: plain, **form.(id, **dances.first(3).each_with_index.to_h { |d, n| ["dance[multi][#{d}]", (n + 1).to_s] })
  when 2 then post "/multis/#{id}", mask: plain, **form.(id, 'dance[multi_category_id]' => category, 'dance[semi_finals]' => '1')
  when 3 then post "/multis/#{id}", mask: plain, **form.(id, 'dance[name]' => ' ', **dances.first(2).to_h { |d| ["dance[multi][#{d}]", '1'] })
  when 4 then post "/multis/#{id}", mask: plain, **form.(id, 'dance[name]' => dances[0], 'dance[heat_length]' => '')
  end
  get "/multis/#{id}/edit", mask: plain
  get "/dances/#{id}/entries", **ranked
end
post '/multis', mask: plain, 'dance[name]' => ' New One ', 'dance[heat_length]' => '3', 'dance[multi_category_id]' => category, 'dance[cost_override]' => '', 'dance[semi_finals]' => '0', **dances.first(3).to_h { |d| ["dance[multi][#{d}]", '1'] }
post '/multis', mask: plain, 'dance[name]' => 'New One', 'dance[heat_length]' => '3', 'dance[multi_category_id]' => '', 'dance[cost_override]' => 'x', 'dance[semi_finals]' => '1', **dances.first(3).to_h { |d| ["dance[multi][#{d}]", '1'] }
(split.last(1) + multis.first(1)).uniq.each { |id| 2.times { post "/multis/#{id}", '_method' => 'delete' } }
post '/entries/reset_ages'
get "/entries?level=#{levels[0]}", **rows
