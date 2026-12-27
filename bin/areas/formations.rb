# Formations: solos with more than two people. The form, and saving; a studio's own have nobody as the couple.
# (What's the same as for any solo is in solos.rb.)
who = ->(where, n) { ids("SELECT id FROM people WHERE id <> 0 AND studio_id IS NOT NULL AND studio_id <> 0 AND (#{where}) ORDER BY id").sample(n, random: rng) }
ages, by_agenda, locked = sql('SELECT track_ages, agenda_based_entries, locked FROM events').first
# (The id Rails gives a dancer's menu has a bracket too many.)
song = [['solo_formation\]\[(\d+)', 'solo_formation_\1'], ['/solos/\d+/song', 'SONG'], ['src="?SONG"?', 'src="SONG"']]

people = ["type = 'Student' AND role = 'Leader'", "type = 'Student' AND role = 'Follower'", "type = 'Student' AND role = 'Both'", "type = 'Professional'",
  "type = 'Student' AND (SELECT count(*) FROM people o WHERE o.studio_id = people.studio_id AND o.type = 'Professional') = 1"].flat_map { |w| who.(w, 2) }.uniq
people.each { |id| get "/formations/new?primary=#{id}", mask: song }
studios = ids("SELECT id FROM studios WHERE id IN (SELECT studio_id FROM people WHERE type = 'Professional') AND id <> 0 ORDER BY id").sample(4, random: rng)
studios.each { |id| get "/formations/new?studio=#{id}", mask: song }
get "/formations/new?studio=#{studios[0]}&primary=#{people[0]}", mask: song if studios[0] && people[0]
get '/formations/new?studio=99999999'
get '/formations/99999999/edit'

# Rails won't save one whose entry isn't valid, which some old ones are.
pro = "((l.type = 'Professional') + (f.type = 'Professional') + (e.instructor_id IS NOT NULL))"
valid = "(e.lead_id = 0 AND e.follow_id = 0 OR #{pro} = 1 OR #{pro} = 2 AND e.instructor_id IS NULL AND (SELECT pro_heats FROM events))"
pick = ->(where, n) { ids("SELECT s.id FROM solos s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id LEFT JOIN people l ON l.id = e.lead_id LEFT JOIN people f ON f.id = e.follow_id WHERE s.id IN (SELECT solo_id FROM formations) AND #{valid} AND (#{where}) ORDER BY s.id").sample(n, random: rng) }
formations = ['e.lead_id = 0 AND e.follow_id = 0', 'e.lead_id = 0 AND e.follow_id = 0 AND e.instructor_id IS NULL', 'e.instructor_id IS NOT NULL AND e.lead_id <> 0', "l.type = 'Professional' AND f.type = 'Professional'", "l.type = 'Professional' AND f.type = 'Student'", "l.type = 'Student' AND f.type = 'Professional'",
  's.id IN (SELECT solo_id FROM formations WHERE NOT on_floor)', 's.id IN (SELECT solo_id FROM formations GROUP BY 1 HAVING count(*) > 9)', 'e.level_id = 0 OR e.age_id = 0', 'h.number < 0', 'h.number = 0',
  's.category_override_id IS NOT NULL', 'h.dance_id IN (SELECT id FROM dances WHERE "order" < 0)', 'l.studio_id <> f.studio_id'].flat_map { |w| pick.(w, 2) }.uniq
couple = ->(id) { sql("SELECT e.lead_id, e.follow_id FROM solos s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id WHERE s.id = #{id}").first }
formations.each do |id|
  get "/formations/#{id}/edit", mask: song
  couple.(id).uniq.each { |person| get "/formations/#{id}/edit?primary=#{person}", mask: song }
end
# From someone else's page who's in it.
formations.each { |id| ids("SELECT person_id FROM formations WHERE solo_id = #{id} ORDER BY id").last(1).each { |person| get "/formations/#{id}/edit?primary=#{person}", mask: song } }
formations.first(3).each { |id| get "/formations/#{id}/edit?heat=1&return_to=/solos", mask: song }

facts = ->(id) { sql("SELECT e.lead_id, e.follow_id, e.instructor_id, e.level_id, e.age_id, h.dance_id, s.combo_dance_id, h.number, l.type, f.type, l.role, f.role FROM solos s JOIN heats h ON h.id = s.heat_id JOIN entries e ON e.id = h.entry_id JOIN people l ON l.id = e.lead_id JOIN people f ON f.id = e.follow_id WHERE s.id = #{id}").first }
dancers = ->(id) { ids("SELECT person_id FROM formations WHERE solo_id = #{id} ORDER BY id") }
form = lambda do |id, list, **more|
  f = facts.(id)
  me = f[8] != 'Student' && f[9] == 'Student' && f[1] != '0' ? 1 : 0
  fields = { 'solo[primary]' => f[me], 'solo[level]' => f[3], 'solo[dance_id]' => f[5], 'solo[combo_dance_id]' => f[6], 'solo[song]' => '', 'solo[artist]' => 'Someone' }
  fields['solo[partner]'] = f[1 - me] if f[me] != '0'
  fields['solo[role]'] = me.zero? ? 'Leader' : 'Follower' if f[10 + me] == 'Both'
  fields['solo[age]'] = f[4] if ages == '1' && f[8 + me] == 'Student'
  fields['solo[number]'] = f[7] if locked == '1'
  # The instructor's first, as in the form.
  list = list.rotate(list.index(f[2].to_i) || 0)
  list.each_with_index { |person, i| fields["solo[formation][#{i + 1}]"] = person }
  fields.merge(more).merge('_method' => 'patch')
end
save = ->(id, list = dancers.(id), **more) { post "/solos/#{id}", **form.(id, list, **more) }
formations.each { |id| save.(id) }
formations.first(6).each_with_index do |id, i|
  save.(id, 'solo[on_floor]' => '0')
  save.(id, 'solo[on_floor]' => '1')
  extra = who.('1', 3) - dancers.(id) - couple.(id).map(&:to_i)
  save.(id, dancers.(id) + extra)
  save.(id, dancers.(id)[0..-2], 'solo[on_floor]' => '0') if dancers.(id).length > 2
  save.(id, 'solo[level]' => '0', 'solo[age]' => '0') if i < 3
  get "/formations/#{id}/edit", mask: song
end
save.(formations[1], 'return-to' => '/solos') if formations[1]

# New ones: a student's, two students', two professionals', and a studio's own, whose first save adds a Nobody.
dance = ids('SELECT id FROM dances WHERE "order" >= 0 ORDER BY id').first
level, age = ids('SELECT id FROM levels WHERE id <> 0 ORDER BY id').last, ids('SELECT id FROM ages ORDER BY id').first
if dance && level && age && studios.any?
  base = { 'solo[level]' => level, 'solo[dance_id]' => dance, 'solo[combo_dance_id]' => '', 'solo[song]' => 'New', 'solo[artist]' => '' }
  team = ->(list) { list.each_with_index.to_h { |person, i| ["solo[formation][#{i + 1}]", person] } }
  studios.first(2).each do |studio|
    pros, students = who.("type = 'Professional' AND studio_id = #{studio}", 2), who.("type = 'Student' AND studio_id = #{studio}", 12)
    # (Rails adds Nobody when it shows the form, so what that did is kept.)
    get "/formations/new?studio=#{studio}", mask: song, keep: true
    post '/solos', **base, **team.(pros + students), 'solo[primary]' => '0'
    lead = who.("type = 'Student' AND role = 'Leader' AND studio_id = #{studio}", 1).first
    follow = who.("type = 'Student' AND role = 'Follower' AND studio_id = #{studio}", 1).first
    next unless lead && follow
    rest = pros + (students - [lead, follow]).first(3)
    post '/solos', **base, **team.(rest), 'solo[primary]' => lead, 'solo[partner]' => follow, 'solo[age]' => age, 'solo[on_floor]' => '0'
    post '/solos', **base, **team.(rest), 'solo[primary]' => lead, 'solo[partner]' => follow, 'solo[age]' => '0', 'solo[level]' => '0', 'solo[on_floor]' => '1'
    post '/solos', **base, **team.(rest), 'solo[primary]' => lead, 'solo[partner]' => follow, 'solo[age]' => age, 'solo[level]' => '99999'
    made = ids('SELECT max(id) FROM solos').first
    get "/formations/#{made}/edit", mask: song
  end
end
get '/solos'
formations.first(4).each { |id| 2.times { post "/solos/#{id}", '_method' => 'delete', 'primary' => couple.(id)&.first || 0 } }
get '/solos'
