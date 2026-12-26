# A judge's list of heats, its QR code, and the settings on it.
judges = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id")
chosen = ([judges.first, judges.last] + ids("SELECT person_id FROM judges WHERE sort = 'level' OR show_assignments <> 'first' OR review_solos <> 'All'").sample(2, random: rng) +
  ids('SELECT judge_id FROM scores GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1') +
  ids("SELECT judge_id FROM scores JOIN heats ON heats.id = heat_id WHERE category = 'Multi' GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 2") + judges.sample(1, random: rng)).compact.uniq
other = ids("SELECT id FROM people WHERE type <> 'Judge' ORDER BY id LIMIT 1").first

(chosen + [other].compact).each { |id| get "/scores/#{id}/heatlist" }
if (judge = chosen.first)
  ['radio', 'cards', 'emcee', 'recordings', '', 'a b&c'].each { |style| get "/scores/#{judge}/heatlist?#{URI.encode_www_form(style: style)}" }
  get "/scores/#{judge}/heatlist", notice: 'Saved.'
  get "/scores/#{judge}/heatlist/qrcode"
  get "/scores/#{judge}/heatlist/qrcode?style=cards"
end
get '/scores/99999999/heatlist'
get '/scores/99999999/heatlist/qrcode'
post '/scores/99999999/sort', sort: 'level'
post '/people/99999999/show_assignments', show: 'only'
# A person who isn't a judge gets settings too.
(chosen.first(2) + [other].compact).each do |id|
  post "/scores/#{id}/sort", sort: 'level', style: 'cards', show: 'first'
  post "/scores/#{id}/sort", sort: 'level', style: 'radio'
  post "/people/#{id}/show_assignments", show: 'mixed', style: '', sort: 'level'
  get "/scores/#{id}/heatlist"
  post "/people/#{id}/show_assignments", show: 'only', style: 'emcee'
  post "/scores/#{id}/sort", sort: 'back', style: ''
  get "/scores/#{id}/heatlist?style=cards"
end
