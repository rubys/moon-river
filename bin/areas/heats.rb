# The agenda's page: every section of it, moving heats and couples, undo, renumbering, scratching, and scheduling what's late.
slug = ->(name) { name.downcase.gsub(/[^\w]+/, '-') }
names = sql("SELECT name FROM categories WHERE id IN (SELECT closed_category_id FROM dances UNION SELECT open_category_id FROM dances UNION SELECT solo_category_id FROM dances UNION SELECT multi_category_id FROM dances) ORDER BY \"order\"").flatten
sections = names.map { |name| slug.(name) }.uniq
sections = [sections[0], *sections.drop(1).sample(4, random: rng), 'uncategorized', 'unscheduled'].compact
# (Two who have the same trouble with one heat are in no set order in Rails.)
get '/heats'
sections.each { |cat| get "/heats?cat=#{cat}" }
sections.first(2).each { |cat| get "/heats?cat=#{cat}-continued-" }
get '/heats?cat=nothing-like-it'

numbers = sql('SELECT DISTINCT number FROM heats WHERE number > 0 ORDER BY number').flatten
text = ->(n) { n.to_s.delete_suffix('.0') }
numbers.sample(3, random: rng).each { |n| get "/heats?heat=#{text.(n)}" }
of = ->(n, where = '1') { ids("SELECT id FROM heats WHERE number = #{n} AND #{where} ORDER BY id") }
drop = ->(from, to, id: nil, shift: false, accept: '*/*') { json '/heats/drop', source: from.to_s, target: to.to_s, id: id, shift: shift ? true : nil, accept: accept }
type = ->(from, to, id: nil) { json "/heats/renumber#{"?id=#{id}" if id}", before: text.(from), after: to.to_s }
category = "ifnull((SELECT name FROM categories WHERE id = CASE h.category WHEN 'Open' THEN open_category_id WHEN 'Solo' THEN coalesce((SELECT category_override_id FROM solos WHERE heat_id = h.id), solo_category_id) WHEN 'Multi' THEN multi_category_id ELSE closed_category_id END), 'Uncategorized')"
moves = lambda do
  runs = sql("SELECT #{category}, h.number FROM heats h JOIN dances d ON d.id = h.dance_id WHERE h.number > 0 GROUP BY h.number ORDER BY h.number").group_by(&:first).transform_values { |rows| rows.map(&:last) }
  solos = sql("SELECT number FROM heats WHERE category = 'Solo' AND number > 0 ORDER BY number").flatten
  runs.select { |_, all| all.length > 2 }.to_a.sample(3, random: rng).each do |name, all|
    id = "cat-#{slug.(name)}"
    a, b, c = all.sample(3, random: rng)
    drop.("-#{text.(a)}", "-#{text.(b)}", id: id)
    drop.("-#{text.(b)}", "-#{text.(a)}", id: id)
    type.(c, text.(a), id: id)
    couple, onto = of.(a).first, of.(b).first
    drop.(couple, "-#{text.(c)}", id: id) if couple
    drop.(couple, onto, id: id) if couple && onto && couple != onto
    drop.("-#{text.(b)}", "-#{text.(c)}", id: id, shift: true)
  end
  if solos.length > 2
    from, to = solos.sample(2, random: rng)
    drop.("-#{text.(from)}", "-#{text.(to)}")
    drop.("-#{text.(to)}", "-#{text.(from)}", accept: 'text/html')
  end
  if (last = numbers.last)
    type.(numbers.sample(random: rng), last.to_f.to_i + 5)
    type.(numbers.first, '2.5')
  end
end
locked = sql('SELECT locked FROM events').first.first.to_i == 1
stuck = sql("SELECT content_type FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = blob_id WHERE a.name = 'counter_art'").flatten.any? { |type| type !~ %r{\A(image/(apng|avif|gif|jpeg|png|svg\+xml|webp)|video/(webm|mp4))\z} }
# Undo takes heats back to when the agenda was last locked, so lock it, or lock it again.
unless stuck
  post '/categories/toggle_lock', 'return_to' => '/heats' if locked
  post '/categories/toggle_lock', 'return_to' => '/heats'
end
get '/heats'
moves.()
sections.each { |cat| get "/heats?cat=#{cat}" }
post '/categories/toggle_lock' unless stuck
get '/heats'
moves.()
post '/heats/undo' unless stuck
get '/heats'

# Scratching and restoring, which leaves some of either, and removing.
heats = ids('SELECT id FROM heats WHERE number > 0 ORDER BY id').sample(6, random: rng)
someone = ids("SELECT id FROM people WHERE type = 'Student' ORDER BY id").first
heats.each { |id| post "/heats/#{id}", '_method' => 'delete' }
post "/heats/#{heats[0]}", '_method' => 'delete', 'primary' => someone.to_s if heats[0] && someone
post "/heats/#{heats[1]}", '_method' => 'delete', 'return-to' => '/heats?cat=x' if heats[1]
ids('SELECT id FROM heats WHERE number = 0 ORDER BY id').sample(2, random: rng).each { |id| post "/heats/#{id}", '_method' => 'delete' }
post '/heats/99999999', '_method' => 'delete'
get '/heats'
moves.()
post '/heats/clean'
get '/heats'
post '/heats/renumber'
post '/heats/renumber'
sections.each { |cat| get "/heats?cat=#{cat}" }
get '/heats'
