# Assigning couples to judges, all over again and with judging begun. Each event has its own mix, the same every time: who's there, who
# dances, who has a ballroom, and which categories are judged as a whole.
judges = ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id")
now = "'2026-01-01 00:00:00'"
while judges.length < 3
  id = ids('SELECT max(id) FROM people').first + 1
  prepare("INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (#{id}, 'Judge, Another #{id}', 'Judge', 0, #{now}, #{now})")
  judges << id
end
prepare('UPDATE events SET assign_judges = 1')

mix = rng.rand(6)
if mix.odd?
  # Some are there and some aren't, some have a ballroom.
  prepare("UPDATE events SET ballrooms = #{[1, 2, 3, 5].sample(random: rng)}")
  prepare("UPDATE categories SET ballrooms = #{[2, 3, 6].sample(random: rng)} WHERE id % 3 = #{rng.rand(3)}")
  prepare("DELETE FROM judges WHERE person_id IN (#{judges.join(',')}) AND id NOT IN (SELECT judge_id FROM recordings)")
  taken = ids('SELECT person_id FROM judges')
  (judges - taken).each_with_index do |judge, i|
    next if i == 2
    prepare("INSERT INTO judges (person_id, sort, show_assignments, review_solos, present, ballroom, created_at, updated_at) VALUES (#{judge}, 'back', 'first', 'All', #{i == 3 ? 0 : 1}, '#{%w[A B Both].sample(random: rng)}', #{now}, #{now})")
  end
end
if mix >= 2
  # Judges who dance, one of them the most of anyone.
  dancers = ids("SELECT lead_id FROM entries JOIN heats ON entry_id = entries.id WHERE lead_id <> 0 GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 5")
  judges.first(2).zip([dancers.first, dancers.sample(random: rng)]).each { |judge, dancer| prepare("UPDATE people SET exclude_id = #{dancer} WHERE id = #{judge}") if dancer }
end
if mix >= 4
  prepare('UPDATE events SET student_judge_assignments = 1')
  prepare("UPDATE categories SET use_category_scoring = (id % 2 = #{rng.rand(2)})")
end
# As before anyone is there; or part way through, with the rest to be put right.
if mix % 3 == 0
  prepare('DELETE FROM scores')
else
  prepare("UPDATE scores SET value = NULL, good = NULL, bad = NULL, comments = NULL WHERE heat_id IN (SELECT id FROM heats WHERE number % 3 = #{rng.rand(3)})")
  prepare("UPDATE scores SET comments = ' ' WHERE value IS NULL AND id % 7 = 0")
end

# Some come late, with no judge yet.
late = ids("SELECT id FROM heats WHERE number > 0 AND category <> 'Solo' ORDER BY id").sample(6, random: rng)

get "/scores/#{judges.first}/heatlist"
post "/people/#{judges.first}/assign_judges"
get "/scores/#{judges.first}/heatlist"
get "/people/#{judges.last}"
post "/people/#{judges.last}/assign_judges"
get "/heats"
post "/people/#{judges.last}/reset_assignments"
get "/scores/#{judges.first}/heatlist"
post "/people/#{judges.first}/assign_judges"
late.each { |id| post "/heats/#{id}", _method: 'delete' }
post '/heats/schedule'
# With nobody there, all stays as it is. (Rails says so in red.)
judges.each { |id| json "/people/#{id}/toggle_present" }
post "/people/#{judges.first}/assign_judges", except: 'notice'
