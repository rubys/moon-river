# Heats that are added once the agenda is locked: the Schedule button, with judges who are assigned couples, people who aren't there all day,
# and people who avoid each other. Each event has its own, the same every time.
heats = ids("SELECT id FROM heats WHERE number > 0 ORDER BY id").sample(25, random: rng)
date = sql('SELECT date FROM events').first&.first.to_s[/\A\d{4}-\d\d-\d\d/]
prepare('UPDATE events SET locked = 1')
prepare("UPDATE heats SET number = 0 WHERE id IN (#{heats.join(',')})")
people = ids("SELECT lead_id FROM entries WHERE id IN (SELECT entry_id FROM heats WHERE number = 0) AND lead_id <> 0 UNION SELECT follow_id FROM entries WHERE id IN (SELECT entry_id FROM heats WHERE number = 0) AND follow_id <> 0")
people.sample(6, random: rng).each_slice(2) { |a, b| prepare("UPDATE people SET exclude_id = #{b} WHERE id = #{a}") if b }
if date && rng.rand(3) > 0
  people.sample(4, random: rng).each { |id| prepare("UPDATE people SET available = '#{%w[< >].sample(random: rng)}#{date}T#{%w[10:30 12:00 14:15].sample(random: rng)}' WHERE id = #{id}") }
  prepare('UPDATE events SET heat_length = ifnull(heat_length, 90)')
  prepare("UPDATE categories SET time = '09:00' WHERE id = (SELECT id FROM categories ORDER BY \"order\" LIMIT 1)")
end
prepare("UPDATE events SET max_heat_size = #{[4, 6, 10].sample(random: rng)}, ballrooms = #{[1, 2, 3].sample(random: rng)}") if rng.rand(2) == 1
judges = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id")
if judges.length > 1 && rng.rand(3) > 0
  prepare('UPDATE events SET assign_judges = 1')
  now = "'2026-01-01 00:00:00'"
  prepare("INSERT INTO scores (heat_id, judge_id, created_at, updated_at) SELECT id, CASE id % 2 WHEN 0 THEN #{judges[0]} ELSE #{judges[1]} END, #{now}, #{now} FROM heats WHERE number > 0 AND category <> 'Solo' AND id % 5 <> 0 AND id NOT IN (SELECT heat_id FROM scores WHERE heat_id IS NOT NULL)")
end
get '/heats?cat=unscheduled'
post '/heats/schedule'
get '/heats'
get '/heats?cat=unscheduled'
