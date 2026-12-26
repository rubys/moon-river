# Studios: the list, a studio, its form, and what the form and its buttons do.
all = ids('SELECT id FROM studios ORDER BY id')
some = [all.first, all.last, 0] + ids('SELECT studio1_id FROM studio_pairs UNION SELECT studio2_id FROM studio_pairs').sample(2, random: rng) +
  ids('SELECT id FROM studios WHERE heat_cost IS NOT NULL OR student_heat_cost IS NOT NULL OR default_student_package_id IS NOT NULL').sample(2, random: rng) +
  ids("SELECT id FROM studios WHERE ballroom <> ''").sample(1, random: rng) + all.sample(4, random: rng)
some = (some & all).uniq

get '/studios'
get '/studios', notice: %(O'Hara & "Sons" <b>été</b> was successfully removed.)
get '/studios/new'
get '/studios/99999999'
get '/studios/99999999/edit'
some.each { |id| get "/studios/#{id}"; get "/studios/#{id}/edit" }

names = sql('SELECT id, name FROM studios WHERE id <> 0 ORDER BY id').to_h { |id, name| [id.to_i, name] }
packages = ids("SELECT id FROM billables WHERE type = 'Student' ORDER BY id")
if names.any?
  post '/studios', 'studio[name]' => "  O'Hara & <Sons> ", 'studio[pair]' => names.values.first, 'studio[cost_override]' => '0', 'studio[heat_cost]' => '45.00',
    'studio[solo_cost]' => '50', 'studio[multi_cost]' => '', 'studio[student_cost_override]' => '1', 'studio[student_heat_cost]' => '12.345',
    'studio[student_solo_cost]' => '1e1', 'studio[student_multi_cost]' => '-3.5', 'studio[student_registration_cost]' => '100.10',
    'studio[default_student_package_id]' => packages.last.to_s
  made = all.last + 1
  post '/studios', 'studio[name]' => '   '
  post '/studios', 'studio[name]' => names.values.last, 'studio[pair]' => names.values.first, 'studio[heat_cost]' => '7'
  post '/studios', 'studio[name]' => 'Élan', 'studio[student_heat_cost]' => 'abc', 'studio[heat_cost]' => ' 12.5x', 'studio[solo_cost]' => '.5', 'studio[multi_cost]' => '1,000',
    'studio[student_solo_cost]' => '0.005', 'studio[student_multi_cost]' => '99999.995'
  post '/studios', 'other' => '1'
  get '/studios'

  one, two = names.keys.sample(2, random: rng)
  form = { 'studio[name]' => names[one], 'studio[pair]' => '' }
  post "/studios/#{one}", '_method' => 'patch', **form
  post "/studios/#{one}", '_method' => 'patch', **form, 'studio[name]' => "#{names[one]} Too ", 'studio[cost_override]' => '1', 'studio[heat_cost]' => '19.99',
    'studio[solo_cost]' => '20', 'studio[multi_cost]' => '0', 'studio[ballroom]' => 'B', 'studio[default_student_package_id]' => packages.first.to_s
  get "/studios/#{one}/edit"
  post "/studios/#{one}", '_method' => 'patch', 'studio[cost_override]' => '0', 'studio[heat_cost]' => '19.99', 'studio[student_cost_override]' => '0', 'studio[ballroom]' => '',
    'studio[default_student_package_id]' => ''
  post "/studios/#{one}", '_method' => 'patch', 'studio[name]' => ''
  post "/studios/#{one}", differs: "Rails shows the pairs from before this added one", '_method' => 'patch', 'studio[name]' => '', 'studio[pair]' => "O'Hara & <Sons>"
  post "/studios/#{one}", '_method' => 'patch', 'studio[pair]' => 'No such studio'
  post '/studios/99999999', '_method' => 'patch', **form
  if two
    post "/studios/#{one}", '_method' => 'patch', 'studio[name]' => names[two]
    post "/studios/#{one}", '_method' => 'patch', 'studio[pair]' => names[two]
    post "/studios/#{two}", '_method' => 'patch', 'studio[pair]' => "#{names[one]} Too"
    post "/studios/#{two}/unpair", 'pair' => "#{names[one]} Too"
  end
  post "/studios/#{one}/unpair", 'pair' => 'No such studio'
  post "/studios/#{one}/unpair", 'pair' => "O'Hara & <Sons>"
  get "/studios/#{one}/edit"

  # Removing: one that was paired, the busiest, and those whose people have what's rare.
  rare = ids(<<~SQL).sample(2, random: rng)
    SELECT DISTINCT studio_id FROM people WHERE studio_id <> 0 AND (exclude_id IS NOT NULL OR invoice_to_id IS NOT NULL
      OR id IN (SELECT person_id FROM payments) OR id IN (SELECT person_id FROM answers) OR id IN (SELECT person_id FROM formations))
  SQL
  busiest = ids('SELECT studio_id FROM people WHERE studio_id <> 0 GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1')
  ([made, one] + rare + busiest).uniq.each { |id| post "/studios/#{id}", '_method' => 'delete' }
  post "/studios/#{made}", '_method' => 'delete'
  get '/studios'
  # Event Staff, and with it the judges. (Rails can't draw the list without it; this app can.)
  post '/studios/0', '_method' => 'delete' if all.include?(0)
end
