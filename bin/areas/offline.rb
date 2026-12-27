# The tables a judge's browser downloads, and the changes it sends back: right, wrong, late and twice.
# Rails' copy is brought up to date before it's asked. (bin/schema-check.rb)
prepare 'CREATE INDEX IF NOT EXISTS "index_heats_on_number" ON "heats" ("number")'
get '/offline/1/data'
judges = ids("SELECT judge_id FROM scores GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1") + ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id").sample(2, random: rng)
heats = ids('SELECT id FROM heats WHERE number > 0 ORDER BY id').sample(6, random: rng)
students = ids("SELECT id FROM people WHERE type = 'Student' ORDER BY id").sample(2, random: rng)
category = ids('SELECT id FROM categories ORDER BY id').first
text = ->(v) { v.empty? ? nil : v }
judges.uniq.each do |judge|
  send = ->(changes, id = judge) { ask meth: 'POST', path: "/offline/#{id}/changes", body: changes.is_a?(String) ? changes : JSON.generate(changes), type: 'application/json', keep: true }
  score = ->(heat, **more) { { id: nil, local_id: nil, base_updated_at: nil, heat_id: heat, slot: nil, person_id: nil, value: nil, good: nil, bad: nil, comments: nil }.merge(more) }
  # Some of theirs, changed: up to date, out of date, and with nothing to go by.
  theirs = sql("SELECT id, updated_at, heat_id, slot, person_id, value FROM scores WHERE judge_id = #{judge} ORDER BY id").sample(6, random: rng)
  changed = theirs.each_with_index.map do |(id, at, heat, slot, person, _), i|
    score.(heat.to_i, id: id.to_i, slot: text.(slot)&.to_i, person_id: text.(person)&.to_i, base_updated_at: [at, '2020-01-01 00:00:00', nil][i % 3], value: %w[1 S GH][i % 3], comments: ("Lovely “frame”" if i.odd?))
  end
  send.({ scores: changed, cleared: [], settings: nil })
  send.({ scores: changed }) # twice
  same = changed.map { |c| c.merge(base_updated_at: '2020-01-01 00:00:00') }
  send.({ scores: same })
  if changed.length > 2 # cleared, and given again; cleared twice
    send.({ scores: [score.(changed[0][:heat_id], slot: changed[0][:slot], value: '3')], cleared: [{ id: changed[0][:id], base_updated_at: '2020-01-01 00:00:00' }, { id: changed[1][:id] }] })
    send.({ cleared: [{ id: changed[1][:id], base_updated_at: nil }, { id: 99_999_999 }] })
    send.({ scores: [changed[1]] }) # one that's gone
    send.({ scores: [changed[2].merge(heat_id: heats[0])] }) if heats[0]
  end
  new = heats.each_with_index.map { |heat, i| score.(heat, local_id: [nil, 900_000 + judge * 10 + i, 1][i % 3], slot: ([nil, 1][i % 2]), value: ['1', nil, 'F'][i % 3], good: ('F LF' if i == 1), bad: ('T' if i == 4)) }
  send.({ scores: new })
  send.({ scores: new.reverse })
  send.({ scores: [score.(heats[0])] }) if heats[0]
  send.({ scores: students.map { |s| score.(-category, person_id: s, good: 'GH') } }) if category && students.any?
  send.({ settings: { sort: 'level', show_assignments: 'only' } })
  send.({ settings: { sort: 'level', show_assignments: 'only' } })
  send.({ settings: { sort: nil, show_assignments: nil } })
  send.({})
  # Not as a browser writes them
  one = score.(heats[0] || 1, value: '1')
  ['[]', 'null', '"x"', '3', { scores: {} }, { scores: [1] }, { scores: [one.merge(id: 'x')] }, { scores: [one.merge(local_id: 1.5)] }, { scores: [one.merge(base_updated_at: 3)] }, { scores: [one.except(:slot)] },
   { scores: [one.merge(value: 3)] }, { scores: [one, one.merge(heat_id: -1)] }, { scores: [one.merge(heat_id: '4')] }, { cleared: 1 }, { cleared: ['x'] }, { cleared: [{}] }, { cleared: [{ id: 1, base_updated_at: 1 }] },
   { settings: [] }, { settings: {} }, { settings: { sort: 1, show_assignments: nil } }, { settings: { sort: 'back' } }].each { |bad| send.(bad) }
  send.({ scores: [one] }, 99_999_999)
  send.({ scores: [one] }, 0)
  get "/scores/#{judge}/heatlist"
end
