# Prices: packages, options and their questions, the event's own prices, discounts by age, and who has what.
# (Rails saves nothing of an event whose counter has an old kind of file.)
prepare "UPDATE active_storage_blobs SET content_type = 'image/png' WHERE content_type = 'image/vnd.adobe.photoshop'"
packages = ids("SELECT id FROM billables WHERE type NOT IN ('Option', 'Order') ORDER BY \"order\", id")
options = ids("SELECT id FROM billables WHERE type = 'Option' ORDER BY \"order\", id")
asking = ids('SELECT DISTINCT billable_id FROM questions ORDER BY 1')
seated = ids('SELECT DISTINCT option_id FROM tables WHERE option_id IS NOT NULL ORDER BY 1')
within = ids('SELECT DISTINCT option_id FROM package_includes ORDER BY 1')
event = ids('SELECT id FROM events').first
tab = '/event/settings?tab=Prices'

# The boxes' ids are what Rails makes of a name in pieces, with a ] left in: nothing uses them.
# (Links to the documentation go to its one copy.)
docs = ['href="[^"]*/docs/', 'href="DOCS/']
boxes = { mask: [docs, ['id="billable_(options|packages)\\]\\[(\\d+)"', 'id="billable_\\1_\\2"']] }

look = lambda do |id|
  get "/billables/#{id}/edit", **boxes
  get "/billables/#{id}/missing"
  get "/billables/#{id}/people", mask: [['id="person\[(\d+)\]"', 'id="person_\\1"']]
end
get tab, mask: [docs]
get '/billables'
get '/billables/new?type=package', **boxes
get '/billables/new?type=option', **boxes
get '/billables/99999999/edit'
get '/billables/99999999/missing'
get '/billables/99999999/people'
[*packages.sample(5, random: rng), *options.sample(4, random: rng), *asking.first(2), *seated.first(1), *within.first(2)].uniq.each(&look)
within.first(3).each { |id| get "/people/package/#{id}" }

# The event's prices.
prices = { 'event[package_required]' => '0', 'event[student_package_description]' => "Lunch & <dinner>\r\nA show", 'event[payment_due]' => 'June "1"', 'event[proam_studio_invoice]' => 'P',
           'event[heat_cost]' => '12.345', 'event[solo_cost]' => '$1,234', 'event[multi_cost]' => '', 'event[studio_formation_cost]' => '12345.6', '_method' => 'patch' }
post "/event/#{event}", **prices
get tab, mask: [docs]
post "/event/#{event}", **prices, 'event[package_required]' => '1', 'event[proam_studio_invoice]' => 'A', 'event[student_package_description]' => '', 'event[heat_cost]' => '-5', 'event[pro_heat_cost]' => '3', 'event[pro_solo_cost]' => '4.5', 'event[pro_multi_cost]' => '0'
get tab, mask: [docs]

# What the form sends, from what's there.
fields = lambda do |id, **more|
  type, called, price, couples = sql("SELECT type, name, price, couples FROM billables WHERE id = #{id}").first
  form = { 'billable[type]' => type, 'billable[name]' => called, 'billable[price]' => price }
  form['billable[couples]'] = couples if type != 'Option'
  mine, theirs, box = type == 'Option' ? %w[option_id package_id packages] : %w[package_id option_id options]
  has = ids("SELECT #{theirs} FROM package_includes WHERE #{mine} = #{id}")
  all = type == 'Option' ? ids("SELECT id FROM billables WHERE type IN ('Student', 'Guest', 'Professional')") : options
  all.each { |o| form["billable[#{box}][#{o}]"] = has.include?(o) ? '1' : '0' }
  form.merge(more)
end
save = ->(id, **more) { post "/billables/#{id}", **boxes, **fields.(id, **more), '_method' => 'patch' }
question = ->(n, **q) { q.to_h { |k, v| ["billable[questions_attributes][#{n}][#{k}]", v] } }

chosen = [*packages.sample(2, random: rng), *options.sample(2, random: rng), *within.first(1)].uniq
chosen.each_with_index do |id, i|
  save.(id)
  save.(id, 'billable[price]' => '12.5')
  box, all = packages.include?(id) ? ['options', options] : ['packages', packages]
  save.(id, **all.sample(3, random: rng).each_with_index.to_h { |o, j| ["billable[#{box}][#{o}]", (j % 2).to_s] }) if all.any? && fields.(id).keys.any? { |k| k.include?("[#{box}]") }
  get "/billables/#{id}/edit", **boxes
  save.(id, 'billable[name]' => "  Fish & <Chips> #{i} ")
  # Refused, with what was checked and typed kept.
  save.(id, 'billable[name]' => ' ', 'billable[price]' => '', **all.first(1).to_h { |o| ["billable[#{box}][#{o}]", '1'] })
end
packages.first(1).each { |id| save.(id, 'billable[couples]' => '1'); save.(id, 'billable[type]' => 'Guest') }
# The size of an option's tables, from the page of its tables, leaves the rest alone.
[*seated, *within].uniq.first(2).each { |id| post "/billables/#{id}", 'billable[table_size]' => '7', '_method' => 'patch' }
get tab, mask: [docs]
post '/billables/99999999', 'billable[name]' => 'Nobody', '_method' => 'patch'

# New ones.
post '/billables', **boxes, 'billable[type]' => 'Student', 'billable[name]' => 'Everything', 'billable[price]' => '100', 'billable[couples]' => '1', **options.first(3).to_h { |o| ["billable[options][#{o}]", '1'] }
post '/billables', **boxes, 'billable[type]' => 'Student', 'billable[name]' => ' Everything ', 'billable[price]' => '', 'billable[couples]' => '1', **options.first(2).to_h { |o| ["billable[options][#{o}]", '1'] }
post '/billables', **boxes, 'billable[type]' => 'Guest', 'billable[name]' => 'Everything', 'billable[price]' => '0'
post '/billables', **boxes, 'billable[type]' => 'Option', 'billable[name]' => 'Dinner?', 'billable[price]' => '30', **packages.first(1).to_h { |o| ["billable[packages][#{o}]", '1'] },
  **question.(1, id: '', question_text: 'Beef & <fish>?', question_type: 'radio', choices: "Beef\r\n  Fish & chips \r\n\r\n<None>", order: '0'),
  **question.(2, id: '', question_text: ' ', question_type: 'radio', choices: 'x', order: '1'),
  **question.(3, id: '', question_text: "Allergies?\r\nAny?", question_type: 'textarea', choices: '', order: '2')
post '/billables', **boxes, 'billable[type]' => 'Option', 'billable[name]' => '', 'billable[price]' => '5', **question.(1, id: '', question_text: 'Which?', question_type: 'radio', choices: ' ', order: '0'), **question.(2, id: '', question_text: 'Else?', question_type: 'radio', choices: '', order: '1')
post '/billables', **boxes, 'billable[type]' => 'Option', 'billable[name]' => '', 'billable[price]' => '5', **question.(1, id: '', question_text: 'Which?', question_type: 'other', choices: 'A', order: '0'), **question.(2, id: '', question_text: 'Why?', question_type: 'textarea', choices: '', order: '1')
post '/billables'
get tab, mask: [docs]
get '/billables'

# Questions that are there.
asking.first(2).each do |option|
  asked = sql("SELECT id, question_type, ifnull(\"order\", ''), (SELECT count(*) FROM answers WHERE question_id = questions.id), json_array_length(choices), ifnull(choices, '[]') FROM questions WHERE billable_id = #{option} ORDER BY id")
  all = asked.each_with_index.map { |(id, type, order, _, _, choices), i| [i, { id: id, question_text: "Question #{i}?", question_type: type, choices: JSON.parse(choices).join("\r\n"), order: order }] }
  form = ->(change = {}) { all.map { |i, q| question.(i, **q, **(change[i] || {})) }.reduce({}, :merge) }
  save.(option, **form.())
  get "/billables/#{option}/edit", **boxes
  first = all[0][1]
  if first[:question_type] == 'radio'
    save.(option, **form.(0 => { choices: '' }))
    save.(option, **form.(0 => { choices: first[:choices].lines.drop(1).push("\r\nNew").join }))
  end
  save.(option, **form.(0 => { question_type: first[:question_type] == 'radio' ? 'textarea' : 'radio', choices: 'A' }))
  save.(option, **form.(0 => { question_text: ' ' }))
  save.(option, **form.(0 => { _destroy: '1' }), **question.(9, id: '', question_text: 'One more', question_type: 'textarea', choices: '', order: '9'))
  get "/billables/#{option}/edit", **boxes
  save.(option, **question.(0, id: '99999999', question_text: 'Whose?', question_type: 'textarea', order: '1'))
end

# Dragging, among one type. (Its answer replaces the list that it was in.)
drag = ->(from, to, id, accept: '*/*') { json '/billables/drop', source: from.to_s, target: to.to_s, id: id, shift: false, accept: accept, except: 'notice' }
types = sql("SELECT type, group_concat(id) FROM (SELECT type, id FROM billables ORDER BY \"order\", id) GROUP BY type").map { |t, list| [t == 'Option' ? 'billable-options' : "#{t}-packages", list.split(',')] }
types.select { |_, l| l.length > 1 }.each do |list, l|
  drag.(l[0], l[-1], list)
  drag.(l[-1], l[0], list)
  drag.(*l.sample(2, random: rng), list)
end
types.first(1).each { |list, l| drag.(l[0], l[0], list, accept: 'text/html'); drag.('99999999', l[0], list) }
get tab, mask: [docs]

# Who has a package.
packages.sample(3, random: rng).each do |id|
  type = sql("SELECT type FROM billables WHERE id = #{id}").first[0]
  with = ids("SELECT id FROM people WHERE package_id = #{id} AND studio_id IS NOT NULL ORDER BY id")
  other = ids("SELECT id FROM people WHERE type = '#{type}' AND package_id <> #{id} AND (type <> 'Student' OR level_id IS NOT NULL) AND studio_id IS NOT NULL ORDER BY id")
  none = ids("SELECT id FROM people WHERE type = '#{type}' AND package_id IS NULL AND (type <> 'Student' OR level_id IS NOT NULL) AND studio_id IS NOT NULL ORDER BY id")
  give = ->(on: [], off: []) { post "/billables/#{id}/people", **on.to_h { |p| ["person[#{p}]", '1'] }, **off.to_h { |p| ["person[#{p}]", '0'] }, 'commit' => 'Save ' }
  give.(on: with.first(4), off: none.first(4))
  give.(on: none.first(2))
  give.(off: with.first(1))
  give.(on: other.first(1))
  give.(on: with.first(1), off: none.first(2))
  give.(on: other.drop(1).first(1), off: with.drop(1).first(1))
  get "/billables/#{id}/people", mask: [['id="person\[(\d+)\]"', 'id="person_\\1"']]
end
post "/billables/#{packages[0]}/people" if packages.any?

# Discounts by age.
ages = ids('SELECT id FROM ages ORDER BY id')
if ages.length > 3
  2.times { post '/billables/add-age-costs' }
  get tab, mask: [docs]
  row = ->(key, age, heat, solo, multi) { { "age[#{key}][age_id]" => age.to_s, "age[#{key}][heat_cost]" => heat, "age[#{key}][solo_cost]" => solo, "age[#{key}][multi_cost]" => multi } }
  post '/billables/update-age-costs', **row.(ages[0], ages[0], '10', '20.5', ''), **row.(ages[1], ages[2], '', '7', '')
  get tab, mask: [docs]
  post '/billables/update-age-costs', **row.(ages[0], ages[0], '', '', ''), **row.(ages[2], ages[2], '3', '4', '5.555')
  get tab, mask: [docs]
  post '/billables/update-age-costs', **row.(ages[2], ages[2], '', '', '')
  get tab, mask: [docs]
end

# Removing: with people, tables, questions and packages that have them, or none.
gone = [*asking.first(1), *seated.first(1), *within.last(1), *packages.sample(2, random: rng), *options.sample(1, random: rng)].uniq
gone.each { |id| post "/billables/#{id}", '_method' => 'delete' }
post '/billables/99999999', '_method' => 'delete'
get tab, mask: [docs]
within.first(2).each { |id| get "/people/package/#{id}" } if (within.first(2) & gone).empty?
