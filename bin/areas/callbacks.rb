# Who was called back to each final, the counter, and starting a heat.
# Rails won't save an event whose picture it no longer accepts, so its counter never moves.
prepare "UPDATE active_storage_blobs SET content_type = 'image/png' WHERE content_type = 'image/vnd.adobe.photoshop'"
mask = [
  # Rails starts a formation whose solo has no lead or follow with an &.
  ['(<span class="counter-couple">\s*)& ', '\1'],
  # Rails writes heat 12 as 12.0 here.
  [' - Heat (\d+)\.0(?=\s)', ' - Heat \1'],
  # When the last score was saved, once this has saved some.
  ['(id="last-score-update">)[^<]+', '\1'],
  # This app has its own address for the picture behind the counter.
  ['url\(.*?\); background-size', 'url(); background-size'], ['<source src="[^"]*"', '<source src=""']
]
# Rails lists dances by name, so of those with the same one, as a split makes, it has only the last.
same = sql("SELECT 1 FROM dances d WHERE semi_finals AND EXISTS (SELECT 1 FROM heats WHERE dance_id = d.id AND number >= 1) GROUP BY name HAVING count(*) > 1").any?
judged = '(<td class="row-main text-sm">)([^<]*)'
page = lambda do |**more|
  why = 'dances with the same name' if same
  get '/scores/callbacks', mask: mask, unordered: judged, differs: why, **more
  get '/scores/details/callbacks', mask: mask, unordered: judged, differs: why
  ask meth: 'POST', path: '/scores/callbacks', body: '', type: 'application/json', mask: mask, unordered: judged, differs: why
end
get '/scores/callbacks', unordered: judged, mask: mask.reject { |from, _| from.include?('last-score') }, differs: ('dances with the same name' if same)
page.(notice: 'Saved.')

finals = sql(<<~SQL).map { |number, length| [number.to_f, length.to_i] }.sample(3, random: rng)
  SELECT number, max(d.heat_length) FROM heats h JOIN dances d ON d.id = h.dance_id WHERE number > 0 AND category = 'Multi' AND d.semi_finals GROUP BY number
SQL
judges = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id").first(4)
finals.each do |number, length|
  heats = ids("SELECT id FROM heats WHERE number = #{number} ORDER BY id")
  judges.each do |judge|
    heats.sample(6, random: rng).each { |heat| json "/scores/#{judge}/post", heat: heat, slot: 1, score: 1 }
    heats.sample(2, random: rng).each { |heat| json "/scores/#{judge}/post", heat: heat, slot: 1, score: '' }
  end
  page.()
  # The final's scores
  judges.first(2).each { |judge| heats.first(3).each_with_index { |heat, i| json "/scores/#{judge}/post", heat: heat, slot: length + 1, score: i + 1 } }
  page.()
end

get '/public/counter', mask: mask
['layout=split', 'names=1', 'names=', 'layout=columns&names=1'].each { |query| get "/event/counter?#{query}", mask: mask }
numbers = sql('SELECT DISTINCT number FROM heats WHERE number > 0').map { |r| r[0].to_f }
of = ->(where) { sql("SELECT DISTINCT number FROM heats h WHERE number > 0 AND #{where}").map { |r| r[0].to_f }.sample(2, random: rng) }
(numbers.sample(4, random: rng) + of.("category = 'Solo'") + of.("category = 'Multi'") + of.('EXISTS (SELECT 1 FROM solos s JOIN formations f ON f.solo_id = s.id WHERE heat_id = h.id)')).each do |number|
  json '/event/start_heat', heat: number == number.to_i ? number.to_i : number
  get '/public/counter', mask: mask
end
[0, 99_999, '', 'x'].each do |heat|
  json '/event/start_heat', heat: heat
  get '/public/counter', mask: mask
end
