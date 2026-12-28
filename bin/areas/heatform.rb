# The form for one heat: from each page that links to it, saved as it's given, and with something changed.
by_agenda, limited = rng.rand(3) == 0, rng.rand(2) == 0
prepare("UPDATE events SET locked = #{rng.rand(3) > 0 ? 1 : 0}")
prepare('UPDATE events SET agenda_based_entries = 1') if by_agenda
prepare("UPDATE events SET dance_limit = #{[1, 2, 4].sample(random: rng)}, heat_range_cat = #{rng.rand(2)}") if limited
judges = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id")
if judges.length > 1 && rng.rand(3) > 0
  prepare("UPDATE judges SET present = 0 WHERE person_id = #{judges[1]}")
  prepare('UPDATE events SET assign_judges = 1')
  now = "'2026-01-01 00:00:00'"
  prepare("INSERT INTO scores (heat_id, judge_id, created_at, updated_at) SELECT id, CASE id % 2 WHEN 0 THEN #{judges[0]} ELSE #{judges[1]} END, #{now}, #{now} FROM heats WHERE number > 0 AND category <> 'Solo' AND id % 7 <> 0 AND id NOT IN (SELECT heat_id FROM scores WHERE heat_id IS NOT NULL)")
end
pick = ->(where, n) { ids("SELECT h.id FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id JOIN dances d ON d.id = h.dance_id WHERE h.category <> 'Solo' AND (#{where}) ORDER BY h.id").sample(n, random: rng) }
heats = ["l.type = 'Student' AND f.type = 'Professional'", "l.type = 'Professional' AND f.type = 'Student'", "l.type = 'Student' AND f.type = 'Student'", "l.type = 'Professional' AND f.type = 'Professional'", 'l.id = 0 OR f.id = 0',
  "h.category = 'Open'", "h.category = 'Closed'", "h.category = 'Multi'", 'h.number < 0', 'h.number = 0', 'h.number > 0', 'd."order" < 0', 'h.ballroom IS NOT NULL', 'e.studio_id IS NOT NULL', 'l.studio_id <> f.studio_id',
  '(SELECT count(*) FROM heats o WHERE o.entry_id = e.id) = 1'].flat_map { |w| pick.(w, 2) }.uniq
ages = sql("SELECT track_ages FROM events").dig(0, 0)
facts = ->(id) { sql("SELECT e.lead_id, e.follow_id, e.instructor_id, e.level_id, e.age_id, h.dance_id, h.category, h.number, h.ballroom, l.type, f.type, l.role, f.role FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE h.id = #{id}").first }
me = ->(f) { f[10] == 'Student' && f[1] != '0' ? 1 : 0 }
heats.each do |id|
  f = facts.(id)
  get "/heats/#{id}/edit?primary=#{f[me.(f)]}&return_to=#{URI.encode_www_form_component("/heats?cat=x#heat_#{id}")}"
  get "/heats/#{id}/edit?primary=#{f[1 - me.(f)]}"
end
# Without saying for whom, Rails first adds Nobody to an event that should have them and doesn't.
unnamed = sql('SELECT 1 FROM events WHERE partnerless_entries AND NOT EXISTS (SELECT 1 FROM people WHERE id = 0)').empty?
heats.first(3).each { |id| get "/heats/#{id}/edit" } if unnamed
get '/heats/99999999/edit'
dances = ids('SELECT id FROM dances WHERE "order" >= 0 AND heat_length IS NULL ORDER BY id')
contests = ids('SELECT id FROM dances WHERE "order" >= 0 AND heat_length IS NOT NULL ORDER BY id')
(dances.sample(4, random: rng) + contests.sample(1, random: rng)).each { |d| json '/dances/agenda', id: d.to_s, solo: false }

save = lambda do |id, number: true, **more|
  f = facts.(id)
  i = me.(f)
  fields = { 'heat[primary]' => f[i], 'heat[partner]' => f[1 - i], 'heat[instructor_id]' => f[2], 'heat[level]' => f[3], 'heat[category]' => f[6], 'heat[dance_id]' => f[5] }
  fields['heat[role]'] = i.zero? ? 'Leader' : 'Follower' if f[11 + i] == 'Both'
  fields['heat[age]'] = f[4] if ages == '1' && f[9 + i] == 'Student'
  fields['heat[number]'] = f[7].delete_suffix('.0') if number && f[7].to_f >= 0
  fields['heat[ballroom]'] = f[8] if number && f[7].to_f >= 0
  sent = fields.merge(more.transform_keys(&:to_s))
  # Rails never finds an entry without an instructor, so for two students who have one it offers a blank partner.
  same = f[9] == 'Student' && f[10] == 'Student' && f[2].to_s == '' && f[0] != '0' && f[1] != '0' && (sent.slice('heat[primary]', 'heat[partner]', 'heat[instructor_id]', 'heat[level]', 'heat[age]').to_a - fields.to_a).empty?
  post "/heats/#{id}", differs: ('a blank among the partners' if same), **sent.merge('_method' => 'patch')
end
heats.each_with_index { |id, i| save.(id, number: i.even?) }
levels, all_ages = ids('SELECT id FROM levels ORDER BY id'), ids('SELECT id FROM ages ORDER BY id')
people = ->(where) { ids("SELECT id FROM people WHERE id <> 0 AND studio_id IS NOT NULL AND #{where} ORDER BY id").sample(random: rng) }
one, two = dances.sample(2, random: rng)
heats.each_with_index do |id, i|
  open = facts.(id)[6] != 'Multi'
  case i % 9
  when 0 then save.(id, 'heat[dance_id]' => (open ? one : contests.sample(random: rng) || one).to_s)
  when 1 then save.(id, 'heat[category]' => facts.(id)[6] == 'Open' ? 'Closed' : 'Open') if open
  when 2 then save.(id, 'heat[number]' => ['12.5', '3', ' 7 ', ''].sample(random: rng))
  when 3 then save.(id, 'heat[level]' => levels.sample(random: rng).to_s, 'return-to' => '/heats?cat=y')
  when 4 then save.(id, 'heat[age]' => all_ages.sample(random: rng).to_s, 'heat[ballroom]' => 'B')
  when 5 then save.(id, 'heat[partner]' => (people.("type = 'Professional' AND role = 'Both'") || people.("type = 'Professional'")).to_s)
  when 6 then save.(id, 'judge_id' => judges.first.to_s) if judges.any?
  # Two students need an instructor.
  when 7 then save.(id, 'heat[primary]' => people.("type = 'Student' AND role = 'Leader'").to_s, 'heat[partner]' => people.("type = 'Student' AND role = 'Follower'").to_s, 'heat[instructor_id]' => '', 'return-to' => '/heats')
  when 8 then save.(id, 'heat[dance_id]' => (open ? two : one).to_s, 'heat[number]' => '4') if two
  end
end
save.(heats[1], 'heat[partner]' => '99999999') if heats[1]
heats.first(4).each { |id| get "/heats/#{id}/edit" } if unnamed
get '/heats'
