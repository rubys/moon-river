# Solos: the form, saving, scratching and removing, their order, and a studio's list of them.
pick = ->(where, n) { ids("SELECT s.id FROM solos s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE #{where} ORDER BY s.id").sample(n, random: rng) }
who = ->(where, n) { ids("SELECT id FROM people WHERE id <> 0 AND studio_id IS NOT NULL AND (#{where}) ORDER BY id").sample(n, random: rng) }
formed = 's.id IN (SELECT solo_id FROM formations)'
ages, locked, by_agenda, solo_level = sql('SELECT track_ages, locked, agenda_based_entries, solo_level_id FROM events').first
routines = ids('SELECT id FROM categories WHERE routines ORDER BY id')
# The song's address is signed in Rails; here it's the solo's own.
song = [['/solos/\d+/song', 'SONG'], ['src="?SONG"?', 'src="SONG"']]

# A button there to remove it never worked: it doesn't say for whom.
gone = [['<div class="inline-block ml-2">\s*<form[\s\S]*?</form>\s*</div>', '']]

get '/solos'
get '/solos/99999999/edit'
people = ["type = 'Student' AND role = 'Leader'", "type = 'Student' AND role = 'Follower'", "type = 'Student' AND role = 'Both'", "type = 'Professional'"].flat_map { |w| who.(w, 1) }.uniq
people.each { |id| get "/solos/new?primary=#{id}" }
people.first(2).each { |id| get "/solos/new?primary=#{id}&routine=true" }
ids('SELECT id FROM studios WHERE id <> 0 ORDER BY id').sample(4, random: rng).each { |id| get "/studios/#{id}/solos", mask: song }

student_pro, pro_student = "l.type = 'Student' AND f.type = 'Professional'", "l.type = 'Professional' AND f.type = 'Student'"
couple = "l.type = 'Student' AND f.type = 'Student' AND e.instructor_id IS NOT NULL"
pros = "l.type = 'Professional' AND f.type = 'Professional'"
solos = [student_pro, pro_student, couple, pros, 's.combo_dance_id IS NOT NULL', 's.category_override_id IS NOT NULL', 'h.number < 0', 'h.number = 0', 'h.number > 0', "s.song <> ''",
  "s.id IN (SELECT record_id FROM active_storage_attachments WHERE name = 'song_file')", 'h.dance_id IN (SELECT id FROM dances WHERE "order" < 0)', 'h.dance_id IN (SELECT id FROM dances WHERE solo_category_id IS NULL)',
  'l.studio_id <> f.studio_id', 'e.studio_id IS NOT NULL'].flat_map { |w| pick.("(#{w}) AND NOT #{formed} AND NOT (l.type = 'Student' AND f.type = 'Student' AND e.instructor_id IS NULL)", 2) }.uniq
facts = ->(id) { sql("SELECT e.lead_id, e.follow_id, e.instructor_id, e.level_id, e.age_id, h.dance_id, s.combo_dance_id, s.category_override_id, s.song, s.artist, h.number, l.type, f.type, l.role, f.role FROM solos s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE s.id = #{id}").first }
subject = ->(f) { f[11] == 'Student' ? 0 : f[12] == 'Student' ? 1 : 0 }
solos.each do |id|
  f = facts.(id)
  me = subject.(f)
  get "/solos/#{id}", mask: gone
  get "/solos/#{id}/edit?primary=#{f[me]}", mask: song
  get "/solos/#{id}/edit?primary=#{f[1 - me]}", mask: song
end
solos.first(3).each do |id|
  f = facts.(id)
  get "/solos/#{id}/edit", mask: song
  get "/solos/#{id}/edit?primary=#{f[subject.(f)]}&heat=#{f[10].to_i.abs}", mask: song
  get "/solos/#{id}/edit?primary=#{f[subject.(f)]}&return_to=/solos", mask: song
end

# The menu of categories, as the script asks for it.
dances = ids('SELECT id FROM dances WHERE "order" >= 0 ORDER BY id')
dances.sample(5, random: rng).each_with_index do |d, i|
  json '/dances/agenda', id: d.to_s, solo: true
  json '/dances/agenda', id: d.to_s, solo: true, solo_id: solos[i].to_s if solos[i]
end

form = lambda do |id, **more|
  f = facts.(id)
  me = subject.(f)
  fields = { 'solo[primary]' => f[me], 'solo[partner]' => f[1 - me], 'solo[instructor_id]' => f[2], 'solo[level]' => f[3], 'solo[dance_id]' => f[5], 'solo[combo_dance_id]' => f[6], 'solo[song]' => f[8], 'solo[artist]' => f[9] }
  fields['solo[role]'] = me.zero? ? 'Leader' : 'Follower' if f[13 + me] == 'Both'
  fields['solo[age]'] = f[4] if ages == '1' && f[11 + me] == 'Student'
  fields['solo[number]'] = f[10] if locked == '1'
  fields['solo[category_override_id]'] = f[7] if by_agenda != '1' && !f[7].empty?
  fields.merge(more).merge('_method' => 'patch')
end
save = ->(id, **more) { post "/solos/#{id}", **form.(id, **more) }
level, other_level = ids("SELECT id FROM levels #{"WHERE id >= #{solo_level}" unless solo_level.to_s.empty?} ORDER BY id").values_at(0, 1).map(&:to_s)
age, other_age = ids('SELECT id FROM ages ORDER BY id').values_at(0, 1).map(&:to_s)
solos.each { |id| save.(id) }
if dances.length > 2 && level
  one, two = dances.first(2).map(&:to_s)
  solos.first(4).each_with_index do |id, i|
    save.(id, 'solo[dance_id]' => one, 'solo[combo_dance_id]' => two, 'solo[song]' => "Song é #{i}", 'solo[artist]' => ' An Artist ')
    save.(id, 'solo[level]' => (i.even? ? other_level || level : level))
    get "/solos/#{id}/edit?primary=#{facts.(id)[subject.(facts.(id))]}", mask: song
  end
  save.(solos[4], 'solo[partner]' => who.("type = 'Professional' AND role = 'Both'", 1).first || facts.(solos[4])[1 - subject.(facts.(solos[4]))], 'solo[role]' => 'Leader') if solos[4]
  save.(solos[5], 'solo[age]' => other_age || age) if solos[5]
  save.(solos[6], 'solo[number]' => '12.5') if solos[6]
  save.(solos[7], 'solo[dance_id]' => '99999999') if solos[7]
  save.(solos[0], 'return-to' => '/solos') if solos[0]
  save.(solos[1], 'solo[category_override_id]' => routines.first.to_s) if solos[1] && routines.any?
  save.(solos[2], 'solo[level]' => '99999') if solos[2] && solos.length > 2

  student = who.("type = 'Student' AND role = 'Leader'", 1).first
  pro = student && who.("type = 'Professional' AND role <> 'Leader' AND studio_id = (SELECT studio_id FROM people WHERE id = #{student})", 1).first
  partner = student && who.("type = 'Student' AND role = 'Follower'", 1).first
  if student && pro
    base = { 'solo[primary]' => student, 'solo[partner]' => pro, 'solo[instructor_id]' => pro, 'solo[level]' => level, 'solo[age]' => age, 'solo[dance_id]' => one, 'solo[combo_dance_id]' => '', 'solo[song]' => 'New', 'solo[artist]' => '' }
    post '/solos', **base
    post '/solos', **base, 'solo[combo_dance_id]' => two
    post '/solos', **base, 'solo[category_override_id]' => routines.first.to_s if routines.any?
    post '/solos', **base, 'solo[partner]' => partner if partner
    post '/solos', **base, 'solo[level]' => '99999'
    post '/solos', **base, 'solo[partner]' => '99999999'
  end
end
get '/solos'

# Dragging one to another's place, up and down.
order = sql("SELECT s.id, coalesce(s.category_override_id, d.solo_category_id) FROM solos s JOIN heats h ON h.id = s.heat_id JOIN dances d ON d.id = h.dance_id ORDER BY s.\"order\", s.id").group_by(&:last).values.map { |g| g.map(&:first) }.max_by(&:length) || []
# (Rails won't move anything past an entry it finds invalid, which some old ones are.)
invalid = sql("SELECT count(*) FROM solos s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id LEFT JOIN people i ON i.id = e.instructor_id
  WHERE (e.lead_id <> 0 OR e.follow_id <> 0) AND (i.type <> 'Professional' OR (l.type = 'Professional') + (f.type = 'Professional') + (e.instructor_id IS NOT NULL) NOT IN (1, CASE WHEN e.instructor_id IS NULL AND (SELECT pro_heats FROM events) THEN 2 ELSE 1 END))").dig(0, 0) != '0'
if order.length > 3 && !invalid
  json '/solos/drop', source: order[-1], target: order[1], id: 'x'
  json '/solos/drop', source: order[0], target: order[2], id: 'x'
  json '/solos/drop', source: order[2], target: order[2], id: 'x'
  get '/solos'
end
post '/solos/sort_level' if order.any?
get '/solos'

solos.each { |id| 2.times { post "/solos/#{id}", '_method' => 'delete', 'primary' => facts.(id)[subject.(facts.(id))] } }
post "/solos/#{solos[0]}", '_method' => 'delete', 'primary' => '99999999' if solos[0]
get '/solos'
