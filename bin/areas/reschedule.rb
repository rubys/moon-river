# Redo with settings the event doesn't have: another order of heats, other limits, locked categories, parts, people who
# aren't there all day, and people who avoid each other. Each event gets its own, the same every time.
pick = ->(list) { list.sample(random: rng) }
date = sql('SELECT date FROM events').first&.first.to_s[/\A\d{4}-\d\d-\d\d/]
prepare("UPDATE events SET locked = 0, heat_order = '#{pick.(%w[L D R A B])}', intermix = #{pick.([0, 1, 1])}, heat_range_cat = #{pick.([0, 1])}, " \
  "heat_range_level = #{pick.([0, 1, 3, 6])}, heat_range_age = #{pick.([1, 7])}, max_heat_size = #{pick.(['NULL', 2, 3, 5, 8, 12])}")
cats = ids('SELECT id FROM categories ORDER BY "order"')
prepare("UPDATE categories SET locked = id IN (#{cats.sample(2, random: rng).join(',')})")
prepare("UPDATE categories SET max_heat_size = #{pick.([2, 4, 7])} WHERE id = #{pick.(cats)}") if cats.any?
prepare("UPDATE categories SET split = '#{pick.(['5', '10', '4,9', '12, 3', '1'])}' WHERE id IN (#{cats.sample(2, random: rng).join(',')})") if cats.any?
people = ids("SELECT id FROM people WHERE id IN (SELECT lead_id FROM entries UNION SELECT follow_id FROM entries) AND id <> 0 ORDER BY id")
people.sample(8, random: rng).each_slice(2) { |a, b| prepare("UPDATE people SET exclude_id = #{b} WHERE id = #{a}") if b }
if date && pick.([true, true, false])
  people.sample(4, random: rng).each { |id| prepare("UPDATE people SET available = '#{pick.(%w[< >])}#{date}T#{pick.(%w[10:30 12:00 14:15 17:00])}' WHERE id = #{id}") }
  prepare('UPDATE events SET heat_length = ifnull(heat_length, 90)')
  prepare("UPDATE categories SET time = '#{pick.(%w[09:00 10:00])}' WHERE id = #{cats.first}") if cats.any?
end
# (Some have no place, and some are out of order.)
heats = ids('SELECT id FROM heats ORDER BY id')
prepare("UPDATE heats SET number = 0 WHERE id IN (#{heats.sample(5, random: rng).join(',')})")
prepare("UPDATE heats SET number = -number WHERE id IN (#{heats.sample(3, random: rng).join(',')})")
post '/heats/redo'
get '/categories'
post '/heats/redo'
