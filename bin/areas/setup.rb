# The event's summary, the pages of its settings and what they save, its lists of ages, levels and dances, and the resets.
event, track_ages, include_open, include_closed = sql('SELECT id, track_ages, include_open, include_closed FROM events').first
name, date, heat_length = sql("SELECT name, coalesce(date, ''), coalesce(heat_length, '') FROM events").first
docs = ['href="[^"]*/docs/', 'href="DOCS/']
# (Rails signs the address of what's behind the counter.)
art = ['(?m)(<(?:img|source)[^>]*src=")[^"]*(?:active_storage|counter-art)[^"]*', '\1ART']
# Its own words, as what it warns of there can't happen here.
hints = ['(?m)<div data-controller="info-box">.*?</ul>\s*</li>.*?</ul>\s*</div>|<div data-controller="info-box">.*?</ul>\s*</div>', '']
# A list of judges that isn't closed, and a stray bracket.
slips = [['</u>', '</ul>'], ['>>Reset open', '>Reset open']]
# (Rails can't be asked to sign for the picture of an event that has one behind its counter: test/settings.mjs looks at that.)
pictured = sql("SELECT 1 FROM active_storage_attachments WHERE record_type = 'Event'").any?
tabs = %w[Description Options Judging Staff Heats Advanced] - (pictured ? %w[Heats] : [])
# Showcase counts someone twice who has an option twice: in their package, and written down for them with their table.
twice = sql('SELECT 1 FROM people p JOIN package_includes i ON i.package_id = p.package_id JOIN person_options o ON o.person_id = p.id AND o.option_id = i.option_id UNION SELECT 1 FROM person_options GROUP BY person_id, option_id HAVING count(*) > 1').any?
option_counts = twice ? [['(?m)(<h2[^>]*>Options</h2>\s*<ul.*?</ul>)', '']] : []
# (Studios with as many heats as each other come in any order there.)
summary = -> { get '/event/summary', mask: option_counts, ties: '(?m)(Heats, by Studio</h2>\s*<ul[^>]*>)(.*?)</ul>' }
pages = -> { tabs.each { |tab| get "/event/settings?tab=#{tab}", mask: [docs, art, *slips] } }
summary.()
pages.()
# (With nothing entered it's a page to copy another event from.)
get '/event/settings', mask: [docs, art, *slips] if sql("SELECT 1 FROM studios WHERE name <> 'Event Staff'").any?
%w[levels ages].each { |list| get "/event/#{list}", mask: [hints] }
plain = sql('SELECT 1 FROM dances WHERE "order" < 0 OR heat_length IS NOT NULL').empty?
get '/event/dances', mask: [hints] if plain

# (Rails saves nothing of an event whose counter has an old kind of file.)
return if sql("SELECT 1 FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = blob_id WHERE a.record_type = 'Event' AND content_type NOT LIKE 'image/%' AND content_type NOT LIKE 'video/%' UNION SELECT 1 FROM active_storage_blobs WHERE content_type = 'image/vnd.adobe.photoshop'").any?
save = ->(tab = nil, **fields) { post "/event/#{event}", '_method' => 'patch', **(tab ? { 'tab' => tab } : {}), **fields.to_h { |k, v| ["event[#{k}]", v.to_s] }, mask: [docs, art, *slips] }

# Its own date, and others: a range, one day, none, words, and what isn't a date.
save.('Description', name: name, theme: '', location: "A & B\r\n1 Main St\r\n", date: date, heat_length: heat_length, solo_length: '')
get '/event/settings?tab=Description', mask: [docs]
[%w[2027-03-05 2027-03-07], %w[2027-03-05 2027-03-05], ['2027-03-05', ''], ['', '']].each do |from, to|
  save.('Description', name: "#{name} ", start_date: from, end_date: to, heat_length: '75.5')
  get '/event/settings?tab=Description', mask: [docs]
end
save.('Description', name: 'Test <1>', theme: 'Zz & "co"', location: "\r\n", date: 'March 5-7, 2027', heat_length: 90)
get '/event/settings?tab=Description', mask: [docs]
# (With nothing entered, Rails answers this with the page to copy from another event.)
save.(nil, name: name, date: 'to be decided') if sql("SELECT 1 FROM studios WHERE name <> 'Event Staff'").any?
save.('Description', name: 'Not this', date: 'to be decided', location: 'nor this')
get '/event/settings?tab=Description', mask: [docs]
save.('Description', name: name, date: date)

flip = ->(v) { v.to_i.zero? ? 1 : 0 }
save.('Options', column_order: [1, 2].sample(random: rng), ballrooms: [1, 2, 3, 5, 6].sample(random: rng), heat_order: %w[L R A B D].sample(random: rng), pro_am: %w[G L].sample(random: rng), intermix: rng.rand(2),
  backnums: rng.rand(2), track_ages: flip.(track_ages), include_open: 0, include_closed: 1, pro_heats: rng.rand(2), agenda_based_entries: rng.rand(2), independent_instructors: 1, strict_scoring: 1)
pages.()
summary.()
post '/heats/reset_closed'
get '/event/settings?tab=Advanced', mask: slips
save.(nil, intermix: 0, include_open: 1, include_closed: 0, track_ages: track_ages)
pages.()
post '/heats/reset_open'
get '/event/settings?tab=Advanced', mask: slips
save.(nil, intermix: 1, include_open: include_open, include_closed: include_closed)

# Marks change with how heats are scored, and back.
%w[1 G # + & @ 0 1 G].each { |how| save.('Judging', open_scoring: how, closed_scoring: %w[= G # 1].sample(random: rng), solo_scoring: rng.rand(2).zero? ? '1' : '4', multi_scoring: %w[1 G #].sample(random: rng)) }
save.('Judging', judge_comments: 1, judge_recordings: 1, assign_judges: 1, student_judge_assignments: 1, finalist: 'X')
get '/event/settings?tab=Judging', mask: [docs]
save.('Heats', heat_range_cat: 1, heat_range_level: 1, heat_range_age: 0, max_heat_size: '', dance_limit: 0, counter_color: '#aBcDeF', current_heat: 0)
(%w[Judging Heats] & tabs).each { |tab| get "/event/settings?tab=#{tab}", mask: [docs, art, *slips] }
save.(nil, max_heat_size: 7, dance_limit: 4, heat_range_cat: 0, current_heat: 3)
save.('Heats', current_heat: '')
get '/event/settings?tab=Heats', mask: [docs, art] unless pictured
levels = ids('SELECT id FROM levels ORDER BY id')
# (Rails won't, for an event that has a Nobody of another kind.)
save.(nil, solo_level_id: levels.last, partnerless_entries: sql("SELECT 1 FROM people WHERE id <> 0 AND (back = 0 OR name = 'Nobody')").any? ? 0 : 1)
get '/event/settings?tab=Advanced', mask: slips
save.(nil, solo_level_id: '', partnerless_entries: 0)

# The lists: as they are, with a new name in place of one, and with one more at the end, which then goes again.
{ 'levels' => sql('SELECT name FROM levels ORDER BY id').flatten, 'ages' => sql("SELECT category || ': ' || description FROM ages ORDER BY id").flatten }.each do |list, lines|
  next if lines.empty? || lines.map { |l| l[/[^:]*/].strip }.uniq.length < lines.length
  give = ->(what) { post "/event/#{list}", list => what.join("\r\n"), mask: [hints] }
  # (Where they aren't numbered from 1 without gaps, Rails gives everyone the same age, removes a level that's in use, or can't remove the last.)
  next if sql("SELECT 1 WHERE (SELECT min(id) <> 1 OR max(id) <> count(*) FROM #{list})").any?
  give.(lines)
  give.(["Zz new: of it", *lines.drop(1)])
  give.(lines)
  give.([*lines, '', '  Zz last : and least  '])
  get "/event/#{list}", mask: [hints]
  give.(lines)
  get "/event/#{list}", mask: [hints]
end
if plain
  dances = sql('SELECT name FROM dances ORDER BY "order"').flatten
  give = ->(what) { post '/event/dances', dances: what }
  if dances.uniq.length == dances.length && dances.none? { |d| d.match?(/,|\s\s|^\W/) || d != d.strip }
    give.(dances.join("\r\n"))
    give.([*dances.reverse, 'Zz One'].join("\r\n"))
    # (Rails puts everything back, and says it's saved, if a dance goes whose place another takes.)
    give.(dances.join("\n"))
    give.([*dances, '- Zz Two'].join(', '))
    get '/event/dances', mask: [hints]
    give.(dances[..-2].join("\r\n")) unless dances.length < 2
    get '/dances'
  end
end
post '/entries/reset_ages'
post '/scores/reset'
get '/event/settings?tab=Advanced', mask: slips
summary.()
