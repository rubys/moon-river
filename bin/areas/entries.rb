# Entries: two people's heats together. The form, saving it, and scratching or removing them.
some = ->(where, n) { ids("SELECT id FROM entries WHERE #{where} ORDER BY id").sample(n, random: rng) }
who = ->(where, n) { ids("SELECT id FROM people WHERE id <> 0 AND studio_id IS NOT NULL AND (#{where}) ORDER BY id").sample(n, random: rng) }
type_of = ->(column) { "(SELECT type FROM people WHERE people.id = #{column})" }
lead, follow = type_of.('lead_id'), type_of.('follow_id')
heats = ->(where) { "id IN (SELECT entry_id FROM heats WHERE #{where})" }
event = sql('SELECT include_open, include_closed, dance_limit, track_ages, partnerless_entries, agenda_based_entries FROM events').first || []
open, closed, limit, ages, _, by_agenda = event
people = ["type = 'Student' AND role = 'Leader'", "type = 'Student' AND role = 'Follower'", "type = 'Student' AND role = 'Both'", "type = 'Professional' AND role = 'Leader'",
  "type = 'Professional' AND role = 'Follower'", "type = 'Professional' AND role = 'Both'", 'studio_id IN (SELECT studio1_id FROM studio_pairs UNION SELECT studio2_id FROM studio_pairs)',
  "name LIKE '%,%' AND type = 'Student' AND substr(name, 1, instr(name, ',')) IN (SELECT substr(name, 1, instr(name, ',')) FROM people GROUP BY 1 HAVING count(*) > 1)"].flat_map { |w| who.(w, 2) }.uniq
people.each { |id| get "/entries/new?primary=#{id}" }
get '/entries/new?primary=99999999'
get '/entries/couples'

student_pro, pro_student = "#{lead} = 'Student' AND #{follow} = 'Professional'", "#{lead} = 'Professional' AND #{follow} = 'Student'"
couple = "#{lead} = 'Student' AND #{follow} = 'Student' AND instructor_id IS NOT NULL"
entries = [student_pro, pro_student, couple, "#{lead} = 'Professional' AND #{follow} = 'Professional'", 'studio_id IS NOT NULL', heats.('number < 0'), heats.("category = 'Solo'"),
  heats.("category = 'Multi'"), heats.("category = 'Open'"), heats.('number > 0'), heats.('dance_id IN (SELECT id FROM dances WHERE "order" < 0)'), 'lead_id = 0 OR follow_id = 0',
  'id IN (SELECT entry_id FROM heats GROUP BY entry_id, dance_id, category HAVING count(*) > 1)', 'id NOT IN (SELECT entry_id FROM heats)'].flat_map { |w| some.(w, 2) }.uniq
ends = ->(id) { sql("SELECT lead_id, follow_id FROM entries WHERE id = #{id}").first }
# Rails can't show the form for an entry with nobody in it, which a formation has, nor always from Nobody's side if they're a student.
nobody = sql('SELECT type FROM people WHERE id = 0').dig(0, 0)
someone = entries.reject { |id| ends.(id) == %w[0 0] }
someone.each do |id|
  ends.(id).each { |person| get "/entries/#{id}/edit?primary=#{person}" unless person == '0' && nobody == 'Student' }
end
# Without saying for whom, Rails first adds Nobody to an event that should have them and doesn't.
someone.first(3).each { |id| get "/entries/#{id}/edit" } unless nobody == 'Student' || event[4] == '1' && nobody.nil?
get "/entries/#{entries.first}/edit?primary=#{ends.(entries.first)[0]}&next=/entries/couples" if entries.any?
get "/entries/#{entries.first}/edit?primary=99999999" if entries.any?
get '/entries/99999999/edit?primary=1'

# The boxes, as the page has them: each dance under each heading, and how many there are now.
dances = sql('SELECT id, heat_length, "order" FROM dances ORDER BY id')
singles = dances.select { |_, length, _| length.empty? }.map(&:first)
multis = dances.select { |_, length, order| !length.empty? && order.to_i > 0 }.map(&:first)
shown = {}
shown['Closed'] = singles if closed == '1'
shown['Open'] = singles if open == '1'
shown['Multi'] = multis if multis.any?
boxes = lambda do |id, **more|
  # A part of a competition that's split is counted with the rest of it.
  now = id ? sql("SELECT category, coalesce((SELECT w.id FROM dances d JOIN dances w ON w.name = d.name AND w.\"order\" >= 0 WHERE d.id = dance_id AND d.\"order\" < 0), dance_id), count(*)
    FROM heats WHERE entry_id = #{id} AND number >= 0 GROUP BY 1, 2").to_h { |c, d, n| [[c, d], n.to_i] } : {}
  shown.flat_map do |category, list|
    list.map do |dance|
      n = now.fetch([category, dance], 0)
      n += now.fetch([category == 'Open' ? 'Closed' : 'Open', dance], 0) if category != 'Multi' && (open == '1') != (closed == '1')
      n = more[:"#{category}#{dance}"] if more.key?(:"#{category}#{dance}")
      ["entry[entries][#{category}][#{dance}]", n]
    end
  end.to_h
end
kind = shown.keys.find { |k| k != 'Multi' } || 'Multi'
first, second, third = (shown[kind] || []).first(3)
level, other_level = ids('SELECT id FROM levels ORDER BY id').values_at(0, 1).map(&:to_s)
age, other_age = ids('SELECT id FROM ages ORDER BY id').values_at(0, 1).map(&:to_s)
limited = !limit.to_s.empty? || ids('SELECT id FROM dances WHERE "limit" IS NOT NULL OR semi_finals').any?

form = lambda do |id, primary, **more|
  lead, follow, instructor, level, age, studio = sql("SELECT lead_id, follow_id, instructor_id, level_id, age_id, studio_id FROM entries WHERE id = #{id}").first
  fields = { 'entry[primary]' => primary, 'entry[partner]' => primary == lead ? follow : lead, 'entry[instructor_id]' => instructor, 'entry[level]' => level }
  fields['entry[role]'] = primary == lead ? 'Leader' : 'Follower' if sql("SELECT role FROM people WHERE id = #{primary}").dig(0, 0) == 'Both'
  fields['entry[age]'] = age if ages == '1'
  fields['entry[studio_id]'] = studio unless studio.empty?
  fields.merge(boxes.(id, **more.select { |k, _| k.is_a?(Symbol) })).merge(more.reject { |k, _| k.is_a?(Symbol) }).merge('_method' => 'patch')
end
subject = ->(id) { l, f = ends.(id); sql("SELECT type FROM people WHERE id = #{f}").dig(0, 0) == 'Student' ? f : l }
# If a change is refused, Rails goes on showing heats as it had changed them, though it has put them back.
saved = {}
save = lambda do |id, **more|
  scratched = limited && (saved[id] || sql("SELECT 1 FROM heats WHERE entry_id = #{id} AND number < 0").any?)
  saved[id] = true
  post "/entries/#{id}", except: scratched ? %w[page] : nil, **form.(id, subject.(id), **more)
end

# New ones.
if first && level && age
  student = who.("type = 'Student' AND role = 'Leader'", 1).first || who.("type = 'Student'", 1).first
  pro = student && who.("type = 'Professional' AND role <> 'Leader' AND studio_id = (SELECT studio_id FROM people WHERE id = #{student})", 1).first
  partner = student && who.("type = 'Student' AND role = 'Follower'", 1).first
  base = { 'entry[level]' => level, 'entry[age]' => age }
  if student && pro
    make = ->(**more) { post '/entries', **base, 'entry[primary]' => student, 'entry[partner]' => pro, 'entry[instructor_id]' => pro, **more }
    make.(**boxes.(nil, "#{kind}#{first}": 1, "#{kind}#{second}": 1))
    made = ids('SELECT max(id) FROM entries').first + 1
    get "/entries/#{made}/edit?primary=#{student}"
    make.(**boxes.(nil, "#{kind}#{first}": 1)) # more, for the same entry
    make.(**boxes.(nil), 'entry[level]' => other_level || level) # none
    make.(**boxes.(nil, "#{kind}#{first}": 1), 'entry[level]' => '99999')
    multis.first(2).each { |m| make.(**boxes.(nil, "Multi#{m}": 1)) }
    make.('entry[partner]' => '99999999')
  end
  if student && partner
    post '/entries', **base, **boxes.(nil, "#{kind}#{second}": 1), 'entry[primary]' => student, 'entry[partner]' => partner, 'entry[instructor_id]' => (pro || who.("type = 'Professional'", 1).first).to_s
    post '/entries', **base, **boxes.(nil), 'entry[primary]' => student, 'entry[partner]' => partner # no instructor
    post '/entries', **base, **boxes.(nil), 'entry[primary]' => partner, 'entry[partner]' => student, 'entry[instructor_id]' => student
  end
  a, b = who.("type = 'Professional'", 2)
  post '/entries', 'entry[primary]' => a, 'entry[partner]' => b, 'entry[instructor_id]' => a, 'entry[level]' => ids('SELECT max(id) FROM levels').first, **boxes.(nil, "#{kind}#{first}": b ? 1 : 0) if a && b

  # Changes: more, fewer, someone else, another level.
  chosen = entries.select { |id| sql("SELECT 1 FROM entries WHERE id = #{id} AND lead_id <> 0 AND follow_id <> 0 AND (#{student_pro} OR #{pro_student} OR (#{couple}))").any? }
  chosen.each { |id| save.(id) }
  chosen.first(5).each do |id|
    save.(id, "#{kind}#{first}": limited ? 1 : 2, "#{kind}#{second}": 0)
    save.(id, "#{kind}#{first}": 0)
    get "/entries/#{id}/edit?primary=#{subject.(id)}"
    save.(id, "#{kind}#{first}": 1, "#{kind}#{second}": 1)
  end
  chosen.first(4).each_with_index do |id, i|
    save.(id, 'entry[level]' => i.even? ? (other_level || level) : level)
    get "/people/#{subject.(id)}", mask: [['<a class="btn-purple" href="/public/recordings/student/[^"]*">Recordings</a>', '']]
  end
  chosen[4..]&.first(3)&.each do |id|
    another = who.("type = 'Professional' AND role = 'Both'", 1).first
    save.(id, 'entry[partner]' => another, 'entry[role]' => 'Leader') if another
  end
  chosen[7..]&.first(2)&.each { |id| save.(id, 'entry[age]' => other_age || age) }
  save.(chosen.last, 'entry[partner]' => '0') if chosen.any?
  save.(chosen.last, 'entry[next]' => '/entries/couples') if chosen.any?
end

# Rails says that it has scratched the heats of an entry that isn't valid, such as two students
# without an instructor, but doesn't.
valid = entries.reject { |id| sql("SELECT 1 FROM entries JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE entries.id = #{id} AND (l.role = 'Follower' OR f.role = 'Leader' OR (l.type = 'Student' AND f.type = 'Student' AND instructor_id IS NULL))").any? }
valid.each do |id|
  person = subject.(id)
  2.times { post "/entries/#{id}", '_method' => 'delete', 'primary' => person }
end
post '/entries/99999999', '_method' => 'delete', 'primary' => '1'
post "/entries/#{entries.last}", '_method' => 'delete', 'primary' => '99999999' if entries.any?
get '/entries/couples'
