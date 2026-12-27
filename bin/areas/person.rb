# The form for a person: new and edit, what it asks for as it's filled in, saving it, and removing them.
# A date without a year: Rails offers that day of the coming year, and here none is offered.
prepare "UPDATE events SET date = '2025-03-07' WHERE date <> '' AND date NOT GLOB '*[0-9][0-9][0-9][0-9]*'"
some = ->(where, n) { ids("SELECT id FROM people WHERE id <> 0 AND (#{where}) ORDER BY id").sample(n, random: rng) }
studios = ids('SELECT id FROM studios WHERE id <> 0 ORDER BY id')
interesting = ["type = 'Student'", "type = 'Professional'", "type = 'Guest'", "type = 'Judge'", "type NOT IN ('Student', 'Professional', 'Guest', 'Judge')",
  'exclude_id IS NOT NULL', 'invoice_to_id IS NOT NULL', 'table_id IS NOT NULL', "available <> ''", 'independent', "name GLOB '*[^ -~]*'",
  'id IN (SELECT person_id FROM person_options)', 'id IN (SELECT person_id FROM person_options WHERE table_id IS NOT NULL)', 'id IN (SELECT person_id FROM answers)',
  'id IN (SELECT person_id FROM person_options GROUP BY person_id, option_id HAVING count(*) > 1)', 'package_id IN (SELECT package_id FROM package_includes)',
  'package_id IS NULL', "type = 'Student' AND id NOT IN (SELECT lead_id FROM entries UNION SELECT follow_id FROM entries)"].flat_map { |where| some.(where, 1) }.uniq

# Their own page.
dancing = ['id IN (SELECT person_id FROM formations)', 'id IN (SELECT person_id FROM formations WHERE on_floor)', "id IN (SELECT lead_id FROM entries JOIN heats ON entry_id = entries.id WHERE category = 'Solo')",
  'id IN (SELECT follow_id FROM entries JOIN heats ON entry_id = entries.id JOIN solos ON heat_id = heats.id WHERE category_override_id IS NOT NULL)',
  'id IN (SELECT follow_id FROM entries JOIN heats ON entry_id = entries.id JOIN solos ON heat_id = heats.id WHERE combo_dance_id IS NOT NULL)',
  'id IN (SELECT lead_id FROM entries WHERE instructor_id IS NOT NULL)', 'id IN (SELECT instructor_id FROM entries)', 'id IN (SELECT lead_id FROM entries WHERE follow_id = 0)',
  'id IN (SELECT follow_id FROM entries WHERE lead_id = 0)', 'id IN (SELECT lead_id FROM entries JOIN heats ON entry_id = entries.id WHERE number < 0)',
  'id IN (SELECT follow_id FROM entries WHERE studio_id IS NOT NULL)', 'id IN (SELECT lead_id FROM entries WHERE id NOT IN (SELECT entry_id FROM heats))',
  'id IN (SELECT person_id FROM scores WHERE heat_id < 0)', "id IN (SELECT follow_id FROM entries JOIN heats ON entry_id = entries.id JOIN scores ON heat_id = heats.id WHERE category = 'Open')",
  "id IN (SELECT lead_id FROM entries JOIN heats ON entry_id = entries.id JOIN scores ON heat_id = heats.id WHERE category = 'Closed')",
  'id IN (SELECT invoice_to_id FROM people)', "role = 'Both'", "type = 'Emcee'", "type = 'DJ'", "type = 'Student'", "type = 'Professional'",
  "type = 'Judge' AND name IN (SELECT name FROM people WHERE type = 'Professional')"].flat_map { |where| some.(where, 2) }
busiest = ids('SELECT lead_id FROM entries JOIN heats ON entry_id = entries.id WHERE lead_id <> 0 GROUP BY 1 ORDER BY count(*) DESC LIMIT 1')
# The link to a student's recordings has a token that only Rails can make.
recordings = [['<a class="btn-purple" href="/public/recordings/student/[^"]*">Recordings</a>', '']]
look = ->(id) { get "/people/#{id}", mask: recordings }
(interesting + dancing + busiest).uniq.each(&look)
get '/people/99999999'
get "/people/#{interesting.first}", mask: recordings, notice: 'Ü <b>saved</b>' if interesting.any?

get '/people/new'
get '/people/new?source=settings'
get '/people/new?studio=0'
get '/people/new?studio=99999999'
studios.sample(2, random: rng).each { |id| get "/people/new?studio=#{id}" }
get '/people/99999999/edit'
interesting.each { |id| get "/people/#{id}/edit" }
get "/people/#{interesting.first}/edit?return_to=/tables/1/edit%3Foption_id%3D2" if interesting.any?

# What the page asks for when a type, a package or an option is chosen.
packages = sql("SELECT type, id FROM billables WHERE type <> 'Option' ORDER BY id")
options = ids("SELECT id FROM billables WHERE type = 'Option' ORDER BY id")
%w[Student Professional Guest Judge].push('Studio Staff').each do |type|
  json '/people/type', id: nil, type: type, studio_id: (studios.first || 0).to_s
  json '/people/type', id: interesting.first, type: type, studio_id: '0' if interesting.any?
end
packages.sample(4, random: rng).each { |type, id| json '/people/package', id: interesting.sample(random: rng), type: type, package_id: id }
json '/people/package', id: nil, type: 'Student', package_id: ''
asking = sql("SELECT i.package_id, q.billable_id FROM questions q LEFT JOIN package_includes i ON i.option_id = q.billable_id").sample(4, random: rng)
answered = ids('SELECT DISTINCT person_id FROM answers').first || 0
asking.each do |package, option|
  get "/people/get_questions?package_id=#{package}&person_id=#{answered}"
  get "/people/get_questions?option_ids[]=#{option}&option_ids[]=99999&person_id=0"
end
get '/people/get_questions?person_id=0'

independents = sql('SELECT independent_instructors FROM events').dig(0, 0) == '1'
# The form as the page sends it, with `more` changed.
columns = %w[name studio_id type level_id role back exclude_id invoice_to_id package_id table_id]
filled = lambda do |id, **more|
  row = columns.zip(sql("SELECT #{columns.join(', ')} FROM people WHERE id = #{id}").first).to_h
  row['level_id'] = ids('SELECT min(id) FROM levels').first.to_s if row['level_id'].empty?
  row['age_id'] = sql("SELECT coalesce(age_id, (SELECT min(id) FROM ages)) FROM people WHERE id = #{id}").dig(0, 0)
  form = row.transform_keys { |k| "person[#{k}]" }
  sql("SELECT option_id, count(*), max(table_id) FROM person_options WHERE person_id = #{id} GROUP BY 1").each do |option, count, table|
    form["person[options][#{option}]"] = count
    form["person[option_tables][#{option}]"] = table
  end
  sql("SELECT question_id, answer_value, id FROM answers WHERE person_id = #{id}").each_with_index do |(question, answer, answer_id), i|
    form.update("person[answers_attributes][#{i}][question_id]" => question, "person[answers_attributes][#{i}][answer_value]" => answer, "person[answers_attributes][#{i}][id]" => answer_id)
  end
  form['person[independent]'] = sql("SELECT coalesce(independent, 0) FROM people WHERE id = #{id}").dig(0, 0) if independents
  form.merge('_method' => 'patch').merge(more.transform_keys(&:to_s))
end
save = ->(id, **more) { post "/people/#{id}", **filled.(id, **more) }

interesting.each { |id| save.(id) }
taken = sql("SELECT name, type, back FROM people WHERE type = 'Professional' ORDER BY back DESC LIMIT 1").first
if studios.any? && interesting.any?
  level, age = ids('SELECT max(id) FROM levels').first.to_s, ids('SELECT max(id) FROM ages').first.to_s
  person = { 'person[studio_id]' => studios.last.to_s, 'person[type]' => 'Student', 'person[level_id]' => level, 'person[age_id]' => age, 'person[role]' => 'Both',
    'person[back]' => '9001', 'person[exclude_id]' => some.("studio_id = #{studios.last}", 1).first.to_s }
  post '/people', **person, 'person[name]' => "  O'Hara   Smith ,Zoë  <b> "
  made = ids('SELECT max(id) FROM people').first + 1
  get "/people/#{made}/edit"
  post '/people', **person, 'person[name]' => '  '
  post '/people', **person, 'person[name]' => 'Smith, Fred & Wilma', 'person[back]' => '9001'
  post '/people', **person, 'person[name]' => 'Smith, Fred and Wilma', 'person[back]' => ''
  post '/people', **person, 'person[name]' => 'Nobody, Real', 'person[studio_id]' => '99999999', 'person[back]' => ''
  post '/people', **person, 'person[name]' => 'Nowhere, Real', 'person[level_id]' => ''
  post '/people', **person, 'person[name]' => taken[0], 'person[type]' => 'Professional', 'person[back]' => '' if taken
  post '/people', 'person[name]' => 'Judy, Judge', 'person[studio_id]' => '0', 'person[type]' => 'Judge', 'person[level_id]' => level, 'person[role]' => 'Follower', 'person[back]' => '', 'source' => 'settings'
  post '/people', 'person[name]' => 'Judy, Judge', 'person[studio_id]' => '0', 'person[type]' => 'Judge', 'person[level_id]' => level, 'source' => 'settings'
  post '/people', **person, 'person[name]' => 'Pro, New', 'person[type]' => 'Professional', 'person[back]' => '9002', 'person[independent]' => '1',
    **options.first(3).to_h { |id| ["person[options][#{id}]", '2'] }

  dancer, other, third = some.("type IN ('Student', 'Professional') AND studio_id IS NOT NULL", 3)
  if third
    save.(dancer, 'person[name]' => 'Renamed,  Someone', 'person[exclude_id]' => other.to_s, 'return_to' => '/tables/1/edit?option_id=2')
    save.(third, 'person[exclude_id]' => other.to_s) # who no longer avoids the first
    save.(other, 'person[exclude_id]' => dancer.to_s)
    save.(dancer, 'person[exclude_id]' => '')
    save.(dancer, 'person[name]' => '', 'person[exclude_id]' => third.to_s)
    save.(dancer, 'person[name]' => taken[0], 'person[type]' => taken[1])
    save.(dancer, 'person[back]' => '9001')
    save.(dancer, 'person[type]' => 'Guest', 'person[package_id]' => packages.find { |type, _| type == 'Guest' }&.last.to_s)
    save.(dancer, 'person[studio_id]' => studios.first.to_s, 'person[type]' => 'Professional', 'person[independent]' => '1')
    save.(other, 'avail_direction' => '<', 'avail_date' => '2025-03-07', 'avail_time' => '12:30')
    get "/people/#{other}/edit"
    save.(other, 'avail_direction' => '*', 'avail_date' => '2025-03-07', 'avail_time' => '12:30')
    post "/people/#{other}", '_method' => 'patch', 'other' => '1'
  end
  post '/people/99999999', '_method' => 'patch', 'person[name]' => 'Anyone'

  # Packages that include options, and options with tables and questions.
  sql("SELECT id, type FROM people WHERE type IN ('Student', 'Professional', 'Guest') ORDER BY id").sample(4, random: rng).each do |id, type|
    choices = packages.select { |t, _| t == type }.map(&:last)
    choices.sample(2, random: rng).each do |package|
      save.(id, 'person[package_id]' => package, **options.sample(2, random: rng).to_h { |o| ["person[options][#{o}]", '1'] },
        **asking.each_with_index.flat_map { |(_, option), i| ids("SELECT id FROM questions WHERE billable_id = #{option}").map { |q| [i * 10 + q, q] } }
          .flat_map { |i, q| [["person[answers_attributes][#{i}][question_id]", q.to_s], ["person[answers_attributes][#{i}][answer_value]", i.even? ? 'Yes, <b>please</b>' : '']] }.to_h)
      get "/people/#{id}/edit"
    end
  end
  sql('SELECT t.option_id, t.id, p.id FROM tables t JOIN person_options o ON o.option_id = t.option_id JOIN people p ON p.id = o.person_id').sample(3, random: rng).each do |option, table, id|
    save.(id, "person[options][#{option}]" => '1', "person[option_tables][#{option}]" => table)
    save.(id, "person[options][#{option}]" => '3', "person[option_tables][#{option}]" => table)
    save.(id, "person[options][#{option}]" => '1', "person[option_tables][#{option}]" => '')
    get "/people/#{id}/edit"
  end

  # A judge who also dances isn't given themselves to judge: the box on the judge's page.
  judge = some.("type = 'Judge'", 1).first
  # Rails can't save someone whose name is only spaces away from another's.
  pro = some.("type = 'Professional' AND (SELECT count(*) FROM people o WHERE o.type = people.type AND replace(trim(o.name), ', ', ',') = replace(trim(people.name), ', ', ',')) = 1", 1).first
  if judge && pro
    only = "Rails sends all of the judge; the page looks at who they aren't to judge"
    json "/people/#{judge}", meth: 'PATCH', accept: 'application/json', differs: only, except: %w[redirect], person: { exclude_id: pro.to_s }
    json "/people/#{judge}", meth: 'PATCH', accept: 'application/json', differs: only, except: %w[redirect], person: { exclude_id: '' }
  end

  # Someone whose type has changed can have entries that no longer make sense, and Rails says it has
  # scratched their heats when it hasn't.
  save.(dancer) if third
  type_of = ->(column) { "(SELECT type FROM people WHERE people.id = #{column})" }
  odd = "coalesce(instructor_id, 0) = 0 AND #{type_of.('lead_id')} = 'Student' AND #{type_of.('follow_id')} = 'Student'"
  removed = [made, dancer, other, *some.("id IN (SELECT person_id FROM formations) OR id IN (SELECT instructor_id FROM entries)", 1), *some.('id IN (SELECT person_id FROM payments)', 1), judge].compact.uniq -
    ids("SELECT id FROM people WHERE id IN (SELECT lead_id FROM entries WHERE #{odd} UNION SELECT follow_id FROM entries WHERE #{odd} UNION SELECT instructor_id FROM entries WHERE #{odd})")
  removed.each { |id| post "/people/#{id}", '_method' => 'delete' }
  removed.first(4).each { |id| post "/people/#{id}", '_method' => 'delete' }
  removed.first(4).each { |id| get "/people/#{id}/edit" }
  get '/people'
  (dancing + interesting - removed).uniq.sample(5, random: rng).each(&look)
end
