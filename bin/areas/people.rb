# Lists of people, back numbers, and the settings on a judge's page.
%w[/people /people/students /people/guests /people/professionals /people/staff /people/backs].each { |page| get page }
# Rails answers 500 when either of a couple has no level, or no age where those are shown.
get '/people/couples' if sql("SELECT 1 FROM entries JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id JOIN events
  WHERE l.type = 'Student' AND f.type = 'Student' AND (l.level_id IS NULL OR f.level_id IS NULL OR (track_ages AND (l.age_id IS NULL OR f.age_id IS NULL)))").empty?
sorts = %w[name type role level age studio heats solos multis]
%w[/people /people/students /people/professionals].each { |page| sorts.each { |sort| get "#{page}?sort=#{sort}" } }
get '/people/professionals?sort=amcouples'
get '/people/guests?sort=studio'
get '/people/staff?sort=studio'
get '/people', notice: %(O'Hara & "Sons" <b>été</b> was successfully removed.)
get '/people/backs', notice: 'Hello'
sql("SELECT DISTINCT type, coalesce(role, '') FROM people ORDER BY 1, 2").each do |type, role|
  get "/people?type=#{URI.encode_www_form_component(type)}"
  get "/people?#{URI.encode_www_form(type: type, role: role)}" unless role.empty?
end
ids('SELECT DISTINCT level_id FROM people WHERE level_id IS NOT NULL').sample(2, random: rng).each { |id| get "/people?level=#{id}" }
ids('SELECT DISTINCT age_id FROM people WHERE age_id IS NOT NULL').sample(2, random: rng).each { |id| get "/people?age=#{id}&type=Student" }
get '/people?level=99999999'
get '/people?age='
get '/people?type='
billables = sql('SELECT type, id FROM billables ORDER BY id').group_by(&:first).transform_values { |list| list.map { |r| r[1].to_i } }
billables.each_value { |list| list.sample(3, random: rng).each { |id| get "/people/package/#{id}" } }
get "/people/package/#{billables.values.dig(0, 0)}?sort=heats" if billables.any?
get '/people/package/99999999'

# Rails leaves the person out of what it says, and goes to /people/package/16.51, a page there isn't.
chose = sql('SELECT person_id, option_id FROM person_options ORDER BY id').sample(3, random: rng)
chose.each { |person, option| post "/people/#{person}/remove_option", except: %w[redirect notice], 'option' => option }
if chose.any?
  post "/people/#{chose[0][0]}/remove_option", except: %w[redirect], 'option' => chose[0][1]
  post "/people/#{chose[0][0]}/remove_option", 'option' => '99999999'
  get "/people/package/#{chose[0][1]}"
end

# When two people of one type have the same name (but for spaces), Rails gives nobody a number, and doesn't say so.
if sql("SELECT 1 FROM people GROUP BY replace(trim(name), ', ', ','), type HAVING count(*) > 1").empty?
  post '/people/backs', 'pro_numbers' => '101', 'student_numbers' => '201'
  get '/people/backs'
  post '/people/backs', 'pro_numbers' => '500', 'student_numbers' => '500' # the same numbers twice: refused, if there are both
  post '/people/backs', 'pro_numbers' => '7'
  post '/people/backs', 'pro_numbers' => '', 'student_numbers' => '1000'
  get '/people/backs'
end

ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id").sample(2, random: rng).each do |judge|
  2.times { json "/people/#{judge}/toggle_present" }
  json "/people/#{judge}/ballroom", ballroom: 'B'
  json "/people/#{judge}/ballroom"
  json "/people/#{judge}/review_solos", review_solos: 'Even'
  json "/people/#{judge}/review_solos"
  json "/people/#{judge}/toggle_present"
end
json '/people/99999999/toggle_present'
