# What a judge saves: marks, comments, feedback, callbacks and ranks, as the page's scripts send them.
# Each event is tried with some of its own settings changed, in the copies, so that every way of scoring is met.
now = "'2026-01-01 00:00:00'"
variation = rng.rand(8)
case variation
when 1 then prepare "UPDATE events SET solo_scoring = '4'"
when 2 then prepare "UPDATE events SET assign_judges = 1, solo_scoring = '4'"
when 3 then prepare "UPDATE events SET student_judge_assignments = 1; UPDATE categories SET use_category_scoring = 1"
when 4 # and in a later part of a category
  prepare "UPDATE events SET student_judge_assignments = 1, assign_judges = 1; UPDATE categories SET use_category_scoring = 1, split = '5'; DELETE FROM cat_extensions"
  prepare "INSERT INTO cat_extensions (category_id, part, \"order\", start_heat, created_at, updated_at) SELECT id, 2, 5000 + id, (SELECT cast(avg(number) AS integer) FROM heats WHERE number > 0), #{now}, #{now} FROM categories"
when 5 then prepare "UPDATE events SET open_scoring = '&', closed_scoring = '@', assign_judges = 0"
when 6 then prepare "UPDATE events SET open_scoring = '#', closed_scoring = '+', solo_scoring = '1', assign_judges = 0"
end
judges = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id").sample(2, random: rng)
judges = ids("SELECT id FROM people WHERE id <> 0 ORDER BY id LIMIT 1") if judges.empty?
finals = sql(<<~SQL)
  SELECT number, max(coalesce(p.heat_length, d.heat_length)), count(DISTINCT h.id) FROM heats h JOIN dances d ON d.id = h.dance_id LEFT JOIN multis m ON m.dance_id = d.id LEFT JOIN dances p ON p.id = m.parent_id
  WHERE number > 0 AND category = 'Multi' AND (d.semi_finals OR p.semi_finals) GROUP BY number
SQL
finals.map! { |number, length, couples| [number.to_f.to_i, length.to_i, couples.to_i] }
finals = (finals.select { |f| f[2] > 8 }.sample(2, random: rng) + finals.sample(3, random: rng)).uniq
couples = ->(number) { sql("SELECT h.id, dance_id FROM heats h WHERE number = #{number} ORDER BY id").map { |r| r.map(&:to_i) } }

# Where judges score whole categories in rotating ballrooms, Rails leaves out one of two students who dance together.
dropped = sql(<<~SQL).map { |r| r[0].to_f.then { |n| n == n.to_i ? n.to_i : n } }
  SELECT DISTINCT number FROM heats h JOIN entries e ON e.id = entry_id JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id, events
  WHERE student_judge_assignments AND events.ballrooms >= 3 AND l.type = 'Student' AND f.type = 'Student'
SQL

# A formation without dancers: Rails shows [] for their names.
nobody = sql(<<~SQL).map { |r| r[0].to_f.then { |n| n == n.to_i ? n.to_i : n } }
  SELECT number FROM heats JOIN entries e ON e.id = entry_id JOIN solos s ON s.heat_id = heats.id
  WHERE number > 0 AND category = 'Solo' AND lead_id = 0 AND NOT EXISTS (SELECT 1 FROM formations WHERE solo_id = s.id AND on_floor)
SQL
# Rails can't draw a final in a category that's scored as a whole.
undrawn = 'a final where judges score whole categories'

judges.each do |judge|
  mark = ->(heat, **more) { json "/scores/#{judge}/post", heat: heat, **more }
  feedback = ->(heat, **more) { json "/scores/#{judge}/post-feedback", heat: heat, **more }
  %w[Open Closed Solo Multi].each do |category|
    # One heat that's been scored and two others
    list = ids("SELECT h.id FROM heats h JOIN scores s ON s.heat_id = h.id WHERE number > 0 AND category = '#{category}' AND judge_id = #{judge}").sample(1, random: rng) +
      ids("SELECT id FROM heats WHERE number > 0 AND category = '#{category}'").sample(2, random: rng)
    list.each_with_index do |heat, i|
      slot = category == 'Multi' ? { slot: 1 + i } : {}
      mark.(heat, score: '', **slot)
      mark.(heat, score: 'G', **slot)
      mark.(heat, score: 'G', **slot)
      mark.(heat, score: 'S', **slot)
      mark.(heat, test: 'data', comments: "Lovely <b>frame</b> & \"poise\" — ça va\nkeep it up", **(i == 1 ? slot : {}))
      mark.(heat, score: '', **slot) if i > 0
      mark.(heat, test: 'data', comments: '') if i > 0
      mark.(heat, score: 1, **slot)
      mark.(heat, score: '', **slot)
      %w[technique execution technique].each_with_index { |name, n| mark.(heat, score: (17 + n).to_s, name: name) }
      mark.(heat, score: '', name: 'execution') if i == 1
      [{ good: 'LF' }, { good: 'F' }, { bad: 'LF' }, { bad: 'T' }, { bad: 'T' }, { value: '3' }, { value: '4' }, { value: '4' }, { good: 'F' }, { bad: 'LF' }].each { |given| feedback.(heat, **given, **slot) }
      feedback.(heat, value: 'GH', **slot) if i == 2
    end
  end
  # Both students of an amateur couple
  sql("SELECT h.id, lead_id, follow_id FROM heats h JOIN entries e ON e.id = entry_id JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE number > 0 AND l.type = 'Student' AND f.type = 'Student'").sample(2, random: rng).each do |heat, lead, follow|
    mark.(heat.to_i, score: '2', student_id: lead.to_i)
    mark.(heat.to_i, score: 'F', student_id: follow.to_i)
    mark.(heat.to_i, comments: 'Yes', student_id: follow.to_i)
    feedback.(heat.to_i, bad: 'P', student_id: lead.to_i)
  end
  finals.each do |number, length, _|
    # A semi-final's callbacks, then the ranks in a final
    couples.(number).first(7).each { |heat, _| mark.(heat, slot: 1, score: 1) }
    couples.(number).first(1).each { |heat, _| mark.(heat, slot: 1, score: '') }
    get "/scores/#{judge}/heat/#{number}/1", keep: true, crashes: undrawn
    slot = length + 1
    get "/scores/#{judge}/heat/#{number}/#{slot}", keep: true, crashes: undrawn
    there = couples.(number)
    # When either isn't in the final, Rails draws the couples as they were entered, not as they're ranked.
    # With nobody left out that can't be; otherwise the page is asked for again.
    unranked = 'a couple who isn\'t in the final'
    drop = lambda do |from, to, id = "slot-#{slot}", differs: (unranked if there.length > 8)|
      json "/scores/#{judge}/update-rank", source: from.to_s, target: to.to_s, id: id, shift: false, differs: differs
      get "/scores/#{judge}/heat/#{number}/#{id[/\d+/]}", keep: true, crashes: undrawn if differs
    end
    8.times { a, b = there.sample(2, random: rng); drop.(a[0], (b || a)[0]) }
    drop.(there.first[0], there.last[0])
    drop.(there.last[0], there.first[0])
    drop.(there[0][0], there[0][0])
    drop.(there[0][0], 99_999_999, differs: unranked)
    drop.(there[0][0], there[-1][0], "slot-#{slot + 1}") # one that hasn't been opened
    get "/scores/#{judge}/heat/#{number}/#{slot}", keep: true, crashes: undrawn
  end
  any = ids('SELECT max(id) FROM heats WHERE number > 0').first
  if any&.positive?
    json "/scores/#{judge}/post", heat: 99_999_999, score: '1'
    json '/scores/99999999/post', heat: any, score: '1'
    json '/scores/99999999/post-feedback', heat: any, good: 'F'
    json '/scores/99999999/update-rank', source: any.to_s, target: any.to_s, id: 'slot-1'
    # A form's fields, not JSON
    post "/scores/#{judge}/post", heat: any, score: '3'
  end
  # What the pages make of it all
  numbers = sql('SELECT DISTINCT number FROM heats WHERE number > 0').map { |r| r[0].to_f.then { |n| n == n.to_i ? n.to_i : n } } - finals.map(&:first)
  numbers.sample(8, random: rng).each do |n|
    why = 'both students of a couple, in rotating ballrooms' if dropped.include?(n)
    why ||= 'a solo with nobody in it' if nobody.include?(n)
    get "/scores/#{judge}/heat/#{n}", keep: true, differs: why
  end
  get "/scores/#{judge}/heatlist"
end
