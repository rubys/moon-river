# Scores added up while judging goes on, and what an open page asks for when one is saved.
mask = [
  # When the last score was saved, which Rails doesn't say on two of them. Nothing goes by what it is.
  ['(id="last-score-update">)[^<]*', '\\1'],
  # Rails has the link as it is from this page's address.
  ['href="details/multis#', 'href="/scores/details/multis#']
]
# Each update from Rails adds another of the page's hints for studios.
again = [*mask, ['(?m)(<template>\\s*)<div data-controller="info-box">.*?</ul>\\s*</div>\\s*(?=<div id="scores-by-studio)', '\\1']]
pros = sql(<<~SQL)
  SELECT DISTINCT number, dance_id FROM heats h JOIN entries e ON e.id = entry_id JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id
  WHERE l.type = 'Professional' AND f.type = 'Professional' AND h.id IN (SELECT heat_id FROM scores)
SQL
twice = pros.map(&:last).uniq.length < pros.map(&:first).uniq.length
# (Rails rounds a couple's half of a mark up before it works out how much of them all that is, which comes to more than 100% together.)
couples = sql("SELECT 1 FROM scores s JOIN heats h ON h.id = heat_id JOIN entries e ON e.id = entry_id JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE l.type = 'Student' AND f.type = 'Student' AND s.value IS NOT NULL LIMIT 1").any?
parts = couples ? [['>\\d+%<', '>%<']] : []
# (Rails calls a competition whose first couple is scratched heat -24, and has places under the wrong dances where a couple doesn't have one in them all.)
scratched = sql(<<~SQL).any?
  SELECT 1 FROM dances d WHERE name IN (SELECT name FROM dances WHERE multi_category_id IS NOT NULL) AND (SELECT count(DISTINCT number) FROM heats WHERE dance_id = d.id AND number > 0) = 1
    AND (SELECT number FROM heats WHERE dance_id = d.id ORDER BY id LIMIT 1) <= 0
SQL
missing = sql(<<~SQL).any?
  SELECT 1 FROM (SELECT h.dance_id, h.id, count(DISTINCT slot) AS slots FROM heats h JOIN scores s ON s.heat_id = h.id JOIN dances d ON d.id = h.dance_id
    WHERE d.semi_finals AND slot > CASE WHEN (SELECT count(DISTINCT entry_id) FROM heats WHERE dance_id = d.id) > 8 THEN heat_length ELSE 0 END AND value >= '1' GROUP BY h.id) GROUP BY dance_id HAVING min(slots) < max(slots)
SQL
pages = lambda do |**more|
  %w[by-level by-age multis by-studio pros instructor details/by-level details/by-age details/multis].each do |page|
    how = %w[by-level by-age].include?(page) ? { best: true } : { level: page == 'instructor' ? %w[Heats Points] : %w[Points Rank] }
    how[:unordered] = '(Top Studios: )([^<]*)' if page == 'by-studio'
    # (Where two of their heats go by the same name, Rails only has the last.)
    how[:differs] = 'pros who dance something twice' if page == 'pros' && twice
    how[:differs] = 'the heat of a scratched couple' if page.end_with?('multis') && scratched
    how[:differs] = 'a couple without a place in some dance' if page == 'details/multis' && missing
    get "/scores/#{page}", mask: [*mask, *parts], **how, **more
    ask meth: 'POST', path: "/scores/#{page}", body: '', type: 'application/json', mask: [*again, *parts], **how
  end
end
pages.()
