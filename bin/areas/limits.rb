# Who has more heats of a dance than the limit: as the event has it, and then with other limits.
get '/heats/limits'
event = sql('SELECT id FROM events').dig(0, 0)
kinds = ids("SELECT dance_id FROM heats WHERE category IN ('Open', 'Closed') AND dance_id IN (SELECT id FROM dances WHERE \"order\" >= 0) GROUP BY dance_id ORDER BY count(*) DESC, dance_id").first(6)
[[1, 0, true, true], [2, 1, true, true], [3, 0, true, false], [nil, 0, true, true], [0, 1, false, true]].each_with_index do |(limit, together, open, closed), i|
  own = kinds.sample(2, random: rng)
  ask = "UPDATE events SET dance_limit = #{limit || 'NULL'}, heat_range_cat = #{together}, include_open = #{open ? 1 : 0}, include_closed = #{closed ? 1 : 0}"
  prepare(ask) if i == rng.seed % 5
  prepare("UPDATE dances SET \"limit\" = #{1 + rng.rand(4)} WHERE id IN (#{own.join(', ')})") if i == rng.seed % 5 && own.any? && rng.rand(2) == 0
  prepare("UPDATE dances SET semi_finals = 1 WHERE id = #{own.first}") if i == rng.seed % 5 && own.any? && rng.rand(3) == 0
end
get '/heats/limits'
kinds.first(2).each { |id| get "/dances/#{id}/heats" }

# More of a dance for those who have the most, one at a time and then many, new and not, and then fewer.
shows = %w[open closed].select { |k| sql("SELECT include_#{k} FROM events").dig(0, 0) == '1' }.map(&:capitalize)
most = sql("SELECT entry_id, dance_id, h.category, count(*) FROM heats h JOIN entries e ON e.id = entry_id JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE number >= 0 AND category IN ('Open', 'Closed') AND lead_id <> 0 AND follow_id <> 0 AND dance_id IN (SELECT id FROM dances WHERE \"order\" >= 0)
  AND (l.type = 'Student') + (f.type = 'Student') + (instructor_id IS NOT NULL) IN (1, 3) GROUP BY 1, 2, 3 ORDER BY 4 DESC, 1, 2, 3")
both = sql("SELECT e.id, d.id, 'Open', 0 FROM entries e JOIN people p ON p.id IN (lead_id, follow_id) AND p.type = 'Student' AND p.role = 'Both' JOIN dances d ON d.id IN (#{kinds.first(1).join(', ').then { |k| k.empty? ? 0 : k }}) WHERE lead_id <> 0 AND follow_id <> 0
  AND EXISTS (SELECT 1 FROM entries o WHERE o.lead_id = p.id) AND EXISTS (SELECT 1 FROM entries o WHERE o.follow_id = p.id) ORDER BY e.id")
seen = {}
(most.first(4) + most.sample(4, random: rng) + both.first(3)).each do |entry, dance, category, count|
  lead, follow, instructor, level, age, kind, role = sql("SELECT lead_id, follow_id, instructor_id, e.level_id, e.age_id, f.type, coalesce(f.role, '') FROM entries e JOIN people f ON f.id = follow_id WHERE e.id = #{entry}").first
  next if shows.empty? || seen[entry]
  seen[entry] = true
  category = shows.first unless shows.include?(category)
  who = kind == 'Student' ? [follow, lead, 'Follower'] : [lead, follow, 'Leader']
  now = %w[Open Closed].to_h { |k| [k, sql("SELECT count(*) FROM heats WHERE number >= 0 AND entry_id = #{entry} AND dance_id = #{dance} AND category = '#{k}'").dig(0, 0).to_i] }
  now[category] = now.values.sum if shows.length == 1
  base = { 'entry[primary]' => who[0], 'entry[partner]' => who[1], 'entry[role]' => who[2], 'entry[instructor_id]' => instructor, 'entry[level]' => level, 'entry[age]' => age }
  set = ->(counts) { counts.slice(*shows).to_h { |k, n| ["entry[entries][#{k}][#{dance}]", n] } }
  # If a change is refused, Rails goes on showing heats as it had changed them, though it has put them back.
  save = ->(counts) { post "/entries/#{entry}", except: %w[page], **base, **set.(counts), '_method' => 'patch' }
  save.(now.merge(category => now[category] + 1))
  save.(now.merge(category => now[category] + 2))
  save.(now.transform_values { |n| n + 1 }) if shows.length == 2
  post '/entries', **base, **set.(category => 1)
  # With others that could be saved, in an entry that's there and in a new one. (Rails shows those as they were.)
  more = kinds.reject { |d| d == dance }.first(3).to_h { |d| ["entry[entries][#{category}][#{d}]", 1] }
  post '/entries', except: %w[page], **base, **more, **set.(category => 50)
  another = ids('SELECT id FROM levels ORDER BY id').find { |l| l.to_s != level }
  post '/entries', except: %w[page], **base, 'entry[level]' => another, **more, **set.(category => 50) if another
  save.(now.merge(category => [now[category] - 1, 0].max))
end
get '/heats/limits'
