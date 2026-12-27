# The agenda: its order, times and settings, a category's form and what saving it does to dances and heats, parts, breaks and locking.
agenda_based, include_open, include_closed, event_date = sql('SELECT agenda_based_entries, include_open, include_closed, date FROM events').first
cats = ids('SELECT id FROM categories ORDER BY "order"')
parts = sql('SELECT id, part FROM cat_extensions ORDER BY "order"')
sorts = {
  'routines' => ids('SELECT id FROM categories WHERE routines ORDER BY id'), 'pro' => ids('SELECT id FROM categories WHERE pro ORDER BY id'),
  'split' => ids("SELECT id FROM categories WHERE ifnull(split, '') <> '' ORDER BY id"), 'length' => ids('SELECT id FROM categories WHERE duration IS NOT NULL ORDER BY id'),
  'copies' => ids('SELECT DISTINCT c.id FROM categories c JOIN dances d ON d."order" < 0 AND c.id IN (open_category_id, closed_category_id, solo_category_id, multi_category_id, pro_open_category_id, pro_solo_category_id) ORDER BY 1'),
  'multis' => ids('SELECT DISTINCT multi_category_id FROM dances WHERE multi_category_id IS NOT NULL ORDER BY 1')
}
some = [*sorts.values.flat_map { |list| list.sample(2, random: rng) }, *cats.sample(3, random: rng)].uniq
get '/categories'
get '/categories?settings=on'
# (With a year like 0002, Rails offers every day since: 740,000 of them. There, the form has a box for the day here.)
endless = event_date.to_s.start_with?('0002')
get '/categories/new' unless endless
some.each { |id| get "/categories/#{id}/edit" } unless endless
parts.sample(3, random: rng).each { |id, part| get "/categories/#{id}/edit?part=#{part}" }
get '/categories/99999999/edit'

# What the form sends for a category, from what's there: a box for each dance, by name.
columns = { 'Closed' => %w[closed_category_id pro_closed_category_id], 'Open' => %w[open_category_id pro_open_category_id], 'Solo' => %w[solo_category_id pro_solo_category_id], 'Multi' => %w[multi_category_id pro_multi_category_id] }
offered = columns.keys - (include_open.to_i == 1 || sql("SELECT 1 FROM heats WHERE category = 'Open' LIMIT 1").any? ? [] : ['Open']) - (include_closed.to_i == 1 || sql("SELECT 1 FROM heats WHERE category = 'Closed' LIMIT 1").any? ? [] : ['Closed'])
boxes = lambda do |id, but = {}|
  offered.flat_map do |kind|
    all = sql("SELECT name, max(#{columns[kind].map { |c| "#{c} IS #{id || -1}" }.join(' OR ')}) FROM dances WHERE heat_length IS #{'NOT ' if kind == 'Multi'}NULL GROUP BY name ORDER BY min(abs(\"order\"))")
    all.map { |dance, on| ["category[include][#{kind}][#{dance}]", but.fetch([kind, dance], on.to_i).to_s] }
  end.to_h
end
fields = lambda do |id, but = {}, **more|
  called, day, time, long, cost, routines, pro, rooms, size, split = sql("SELECT name, day, time, duration, cost_override, ifnull(routines, 0), ifnull(pro, 0), ballrooms, max_heat_size, split FROM categories WHERE id = #{id}").first
  own = [rooms, size, split].any? { |x| x.to_s != '' }
  form = { 'category[name]' => called, 'category[day]' => day.to_s, 'category[time]' => time.to_s, 'category[duration]' => long.to_s, 'category[cost_override]' => cost.to_s, 'category[routines]' => routines.to_s, 'category[pro]' => pro.to_s,
           'category[customize]' => own ? '1' : '0', 'category[max_heat_size]' => size.to_s, 'category[split]' => split.to_s }
  form['category[ballrooms]'] = rooms.to_s if rooms
  form.merge(boxes.(id, but), more)
end
# (A number that was left blank, when the form's shown again, is a value of "" there and none here.)
blank = [[' value=""(?=[^>]*\[(duration|max_heat_size|split)\])', '']]
save = ->(id, but = {}, **more) { post "/categories/#{id}", mask: blank, **fields.(id, but, **more), '_method' => 'patch' }
# (Rails doesn't find a dance whose name was saved with spaces around it, so its boxes do nothing there.)
dance_names = sql('SELECT DISTINCT name FROM dances WHERE heat_length IS NULL AND "order" >= 0 AND name = trim(name) ORDER BY "order"').flatten
multi_names = sql('SELECT DISTINCT name FROM dances WHERE heat_length IS NOT NULL AND "order" >= 0 ORDER BY "order"').flatten

# As they are, then with everything about them changed.
some.each { |id| save.(id) }
get '/categories'
day = event_date.to_s[/\A\d{4}-\d\d-\d\d/] || 'Saturday'
one, two, three = some.sample(3, random: rng)
save.(one, 'category[name]' => '  Fish & <Chips> "2" ', 'category[time]' => '14:30', 'category[day]' => day, 'category[duration]' => '45', 'category[cost_override]' => '12.5', 'category[customize]' => '1', 'category[ballrooms]' => '2', 'category[max_heat_size]' => '7') if one
get "/categories/#{one}/edit"
get '/categories'
save.(two, 'category[name]' => ' ') if two
save.(two, 'category[name]' => 'Fish & <Chips> "2"') if two
save.(two, { ['Solo', dance_names[0]] => 1, ['Open', dance_names[1]] => 1, ['Closed', dance_names[2]] => 0, ['Multi', multi_names[0]] => 1 }) if two && dance_names.length > 2
# (What the category is for can change with its dances, and back.)
[one, two, three].compact.uniq.each do |id|
  routines, pro = sql("SELECT ifnull(routines, 0), ifnull(pro, 0) FROM categories WHERE id = #{id}").first.map(&:to_i)
  save.(id, 'category[routines]' => (1 - routines).to_s)
  get "/categories/#{id}/edit"
  save.(id, 'category[routines]' => routines.to_s)
  save.(id, 'category[pro]' => (1 - pro).to_s)
  save.(id, { ['Solo', dance_names[-1]] => 1, ['Open', dance_names[-1]] => 0 }, 'category[pro]' => pro.to_s) if dance_names.any?
end
get '/categories'
get '/dances'

# Splitting: into parts of one size, of several, into fewer, and not at all.
big = ids('SELECT id FROM categories c ORDER BY (SELECT count(DISTINCT number) FROM heats JOIN dances d ON d.id = dance_id WHERE c.id IN (open_category_id, closed_category_id, solo_category_id, multi_category_id)) DESC, id LIMIT 2')
big.each do |id|
  ['10', '5, 7', '12 20', '1000'].each { |split| save.(id, 'category[customize]' => '1', 'category[split]' => split) }
  get '/categories'
end
save.(big[0], 'category[customize]' => '1', 'category[split]' => '4, 6') if big[0]
get '/categories'
later = parts.sample(2, random: rng)
later.each { |id, part| post "/categories/#{id}?part=#{part}", '_method' => 'patch', 'cat_extension[day]' => day, 'cat_extension[time]' => '15:45', 'cat_extension[duration]' => '20' }

post '/categories', 'category[name]' => ' A Break ', 'category[time]' => '12:05', 'category[duration]' => '30', 'category[routines]' => '0', 'category[pro]' => '0', 'category[customize]' => '0', **boxes.(nil)
post '/categories', 'category[name]' => 'Pros & Friends', 'category[routines]' => agenda_based.to_s, 'category[pro]' => '1', 'category[customize]' => '1', 'category[split]' => '3', **boxes.(nil, ['Solo', dance_names[0]] => 1, ['Open', dance_names[0]] => 1)
post '/categories', mask: blank, 'category[name]' => '', 'category[time]' => '9:30' unless endless
get '/categories'

# Dragging, by what the rows are called now: categories, parts of them, runs that were interrupted, and what isn't there.
drag = ->(from, to, accept: '*/*') { json '/categories/drop', source: from.to_s, target: to.to_s, id: '', shift: false, accept: accept, except: 'notice' }
# (Rails says that it locked or unlocked what isn't valid for another reason, and didn't: an event whose counter has a file that's no
# longer allowed, or categories with one name. Here it does.)
stuck = sql("SELECT content_type FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = blob_id WHERE a.name = 'counter_art'").flatten.any? { |type| type !~ %r{\A(image/(apng|avif|gif|jpeg|png|svg\+xml|webp)|video/(webm|mp4))\z} }
locked = sql('SELECT locked FROM events').first.first.to_i == 1
2.times do |round|
  break if cats.length < 2
  drag.(cats[0], cats[-1])
  drag.(cats[-1], cats[1])
  drag.(*cats.sample(2, random: rng))
  drag.(cats[1], cats[0], accept: 'text/html')
  parts.sample(2, random: rng).each { |id, part| drag.("#{id}-#{part}", cats.sample(random: rng)) }
  drag.("#{cats.sample(random: rng)}:1", cats[0])
  drag.(99_999_999, cats[0])
  # Once more with the lock the other way.
  break if stuck
  post '/categories/toggle_lock' if round.zero?
end
post '/categories/toggle_lock', 'return_to' => '/heats' if locked && !stuck
get '/categories'
alone = ids('SELECT id FROM categories WHERE name NOT IN (SELECT name FROM categories GROUP BY name HAVING count(*) > 1) ORDER BY "order"')
alone.sample(2, random: rng).each { |id| 2.times { post "/categories/#{id}/toggle_lock" } }
post "/categories/#{alone[0]}/toggle_lock" if alone.any?

# Removing: routines, one with parts, one that dances are in, and what isn't there.
[*sorts['routines'].first(2), *sorts['split'].last(1), *sorts['copies'].first(1), *cats.sample(2, random: rng)].uniq.each { |id| post "/categories/#{id}", '_method' => 'delete' }
post '/categories/99999999', '_method' => 'delete'
get '/categories'
get '/dances'

if endless
  @requests.reject! { |q| q[:meth] == 'GET' && q[:path].match?(%r{/edit|/new}) }
  @requests.each { |q| q[:except] = [*q[:except], 'page'] if q[:path].match?(%r{\A/categories(/\d+)?\z}) && q[:meth] == 'POST' }
end
