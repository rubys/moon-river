# A judge's heat page: each way of scoring, each style, ballrooms, finals, and the emcee's.
# Opening a final saves the ranks it deals out, so finals keep what they do.
judges = ids("SELECT person_id FROM judges WHERE sort = 'level' OR show_assignments <> 'first' OR review_solos <> 'All'").sample(2, random: rng) +
  ids('SELECT judge_id FROM scores WHERE heat_id > 0 GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 2') +
  ids('SELECT judge_id FROM scores WHERE heat_id < 0 GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1') +
  ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id LIMIT 1") + ids("SELECT id FROM people WHERE type <> 'Judge' AND id <> 0 ORDER BY id LIMIT 1")
judges = judges.uniq
numbers = ->(query) { sql(query).map { |r| r[0].to_f.then { |n| n == n.to_i ? n.to_i : n } } }
songs = numbers.("SELECT DISTINCT number FROM heats WHERE number > 0 AND dance_id IN (SELECT dance_id FROM songs)")
finals = numbers.(<<~SQL)
  SELECT DISTINCT number FROM heats JOIN dances ON dances.id = heats.dance_id LEFT JOIN multis ON multis.dance_id = dances.id LEFT JOIN dances p ON p.id = multis.parent_id
  WHERE number > 0 AND category = 'Multi' AND (dances.semi_finals OR p.semi_finals)
SQL
pick = lambda do |category, count|
  numbers.("SELECT DISTINCT number FROM heats WHERE number > 0 AND category = '#{category}'").sample(count, random: rng)
end
heats = pick.('Open', 4) + pick.('Closed', 4) + pick.('Solo', 3) + pick.('Multi', 4) +
  numbers.('SELECT min(number) FROM heats WHERE number > 0 UNION SELECT max(number) FROM heats') +
  numbers.('SELECT number FROM heats WHERE number > 0 GROUP BY number HAVING count(DISTINCT dance_id) > 1').sample(2, random: rng) +
  numbers.('SELECT DISTINCT number FROM heats WHERE number > 0 AND number <> cast(number AS integer)').sample(2, random: rng) +
  numbers.('SELECT DISTINCT number FROM heats WHERE ballroom IS NOT NULL AND number > 0').sample(2, random: rng) +
  numbers.('SELECT DISTINCT number FROM heats JOIN solos ON heat_id = heats.id JOIN formations ON solo_id = solos.id WHERE number > 0').sample(2, random: rng) +
  numbers.("SELECT DISTINCT number FROM heats JOIN scores ON heat_id = heats.id WHERE scores.value LIKE '{%'").sample(2, random: rng) +
  songs.sample(2, random: rng)
heats += numbers.(<<~SQL).sample(8, random: rng) # ballrooms worked out from the agenda
  SELECT DISTINCT number FROM heats JOIN dances d ON d.id = dance_id LEFT JOIN categories c ON c.id = coalesce(d.closed_category_id, d.open_category_id), events
  WHERE number > 0 AND coalesce(c.ballrooms, events.ballrooms) >= 3 AND coalesce(ballroom, '') = '' AND category <> 'Solo'
SQL
# Rails fails on several dances at once when the first is in no category; this app shows them.
broken = numbers.(<<~SQL)
  SELECT h.number FROM heats h JOIN dances d ON d.id = h.dance_id WHERE h.id IN (SELECT min(id) FROM heats WHERE number > 0 GROUP BY number HAVING count(DISTINCT dance_id) > 1)
  AND CASE category WHEN 'Closed' THEN closed_category_id WHEN 'Open' THEN open_category_id ELSE 0 END IS NULL AND heat_length IS NULL
SQL
heats = (heats - [0] - broken).uniq
unfinal = heats - finals
no_player = "the song's player: this app doesn't serve the files yet"
# With their own couples among the others, a judge sees early scores in gray. Rails misreads most dates
# that aren't written 2025-03-07; this app shows no scores as early then.
dated = sql("SELECT coalesce(date, '') = '' OR date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]*' OR assign_judges = 0 FROM events")[0][0] == '1'
# With two solos under one number, Rails names the dancers of one and scores the other; and it shows a
# formation without dancers as [].
muddled = numbers.("SELECT number FROM heats WHERE number > 0 AND category = 'Solo' GROUP BY number HAVING count(*) > 1") +
  numbers.("SELECT number FROM heats JOIN entries e ON e.id = entry_id JOIN solos s ON s.heat_id = heats.id WHERE number > 0 AND category = 'Solo' AND lead_id = 0 AND NOT EXISTS (SELECT 1 FROM formations WHERE solo_id = s.id AND on_floor)")
odd = lambda do |judge, heat|
  next 'two solos at once, or nobody in one' if muddled.include?(heat)
  "a date Rails misreads" if !dated && (ids("SELECT count(*) FROM people WHERE type = 'Judge'")[0] < 2 || ids("SELECT 1 FROM judges WHERE person_id = #{judge} AND show_assignments = 'mixed'").any?)
end
judges.each_with_index do |judge, i|
  (i.zero? ? unfinal : unfinal.sample(8, random: rng)).each do |heat|
    get "/scores/#{judge}/heat/#{heat}", differs: odd.(judge, heat)
    get "/scores/#{judge}/heat/#{heat}?style=cards", differs: odd.(judge, heat) if i < 3
    get "/scores/#{judge}/heat/#{heat}?style=emcee", differs: odd.(judge, heat) || (no_player if songs.include?(heat)) if i < 2
  end
end
if (judge = judges.first)
  pick.('Multi', 2).reject { |n| finals.include?(n) }.each { |heat| (0..3).each { |slot| get "/scores/#{judge}/heat/#{heat}/#{slot}?style=", differs: odd.(judge, heat) } }
  %w[none even odd all].each { |solos| get "/scores/#{judge}/heat/#{heats.first}?solos=#{solos}", differs: odd.(judge, heats.first) } if heats.any?
  get "/scores/#{judge}/heat/#{heats.first}?style=radio", notice: 'Saved.', differs: odd.(judge, heats.first) if unfinal.include?(heats.first)
  get "/scores/#{judge}/heat/99999"
  get "/scores/#{judge}/heat/first"
end
get "/scores/99999999/heat/#{heats.first || 1}"
finals.sample(4, random: rng).each do |heat|
  length = sql("SELECT max(coalesce(p.heat_length, d.heat_length)) FROM heats JOIN dances d ON d.id = heats.dance_id LEFT JOIN multis m ON m.dance_id = d.id LEFT JOIN dances p ON p.id = m.parent_id WHERE number = #{heat}")[0][0].to_i
  judges.first(3).each do |judge|
    [nil, *1..length * 2].each { |slot| get "/scores/#{judge}/heat/#{heat}#{"/#{slot}" if slot}", keep: true, differs: odd.(judge, heat) }
    get "/scores/#{judge}/heat/#{heat}/#{length + 1}?style=cards", keep: true, differs: odd.(judge, heat)
    get "/scores/#{judge}/heat/#{heat}/#{length + 1}?style=emcee", keep: true, differs: (no_player if songs.include?(heat))
  end
end
