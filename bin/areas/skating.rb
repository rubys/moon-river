# How the places of a competition were worked out.
# Each part of one that's split has heats of its own here. Where they share one, Rails tells of the marks of all of them for each.
# (And it has whoever leads under Student, whether they are or not.)
prepare <<~SQL
  UPDATE events SET column_order = 1;
  UPDATE heats SET number = 5000 + dance_id + number / 10000 WHERE number > 0 AND dance_id IN (SELECT id FROM dances WHERE semi_finals)
    AND number IN (SELECT number FROM heats WHERE number > 0 GROUP BY number HAVING count(DISTINCT dance_id) > 1);
SQL
mask = [
  ['(id="last-score-update">)[^<]*', '\\1'],
  ['href="[^"]*/docs/experimental/', 'href="/docs/experimental/'],
  # Rails has 3.0 in some places, and one competitors.
  ['(\\d)\\.0(?=\\D)', '\\1'],
  # Rails counts those of whoever is first, who may lack a place in some.
  ['across \\d+ dances?', 'across'],
  ['\\b1 (competitor|finalist|dance|mark|entr)(s|ies|y)?\\b', '1 \\1'],
]
# (Rails goes by back numbers, and has one of those with the same.)
alike = ids(<<~SQL)
  SELECT DISTINCT h.dance_id FROM heats h JOIN entries e ON e.id = entry_id JOIN people l ON l.id = lead_id JOIN dances d ON d.id = dance_id WHERE d.semi_finals
  GROUP BY h.dance_id, l.back HAVING count(DISTINCT e.id) > 1 OR l.back IS NULL
SQL
# (And it has places under the wrong dances where a couple doesn't have one in them all.)
missing = ids(<<~SQL)
  SELECT dance_id FROM (SELECT h.dance_id, h.id, count(DISTINCT slot) AS slots FROM heats h JOIN scores s ON s.heat_id = h.id JOIN dances d ON d.id = h.dance_id
    WHERE d.semi_finals AND slot > CASE WHEN (SELECT count(DISTINCT entry_id) FROM heats WHERE dance_id = d.id) > 8 THEN heat_length ELSE 0 END AND value >= '1' GROUP BY h.id) GROUP BY dance_id HAVING min(slots) < max(slots)
SQL
some = ids('SELECT DISTINCT d.id FROM dances d JOIN heats h ON h.dance_id = d.id JOIN scores s ON s.heat_id = h.id WHERE d.semi_finals ORDER BY d.id')
none = ids('SELECT id FROM dances WHERE semi_finals ORDER BY id') - some
some.each do |id|
  how = { mask: mask, level: %w[Rank], sorted: '#\\d+(?:, #\\d+)+' }
  how[:differs] = 'couples with the same back number' if alike.include?(id)
  how[:differs] = 'a couple without a place in some dance' if missing.include?(id)
  get "/scores/skating/#{id}", **how
  ask meth: 'POST', path: "/scores/skating/#{id}", body: '', type: 'application/json', **how
end
# Not danced yet, and not there. (For one of another kind Rails fails: it means to say so on the page of multi-dances.)
[*none.first(2), 99999999].each { |id| get "/scores/skating/#{id}", mask: mask }
