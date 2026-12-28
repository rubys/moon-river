# Who has more heats of a dance than the limit: as the event has it, and then with other limits.
get '/heats/limits'
event = sql('SELECT id FROM events').dig(0, 0)
kinds = ids("SELECT dance_id FROM heats WHERE category IN ('Open', 'Closed') GROUP BY dance_id ORDER BY count(*) DESC, dance_id").first(6)
[[1, 0, true, true], [2, 1, true, true], [3, 0, true, false], [nil, 0, true, true], [0, 1, false, true]].each_with_index do |(limit, together, open, closed), i|
  own = kinds.sample(2, random: rng)
  ask = "UPDATE events SET dance_limit = #{limit || 'NULL'}, heat_range_cat = #{together}, include_open = #{open ? 1 : 0}, include_closed = #{closed ? 1 : 0}"
  prepare(ask) if i == rng.seed % 5
  prepare("UPDATE dances SET \"limit\" = #{1 + rng.rand(4)} WHERE id IN (#{own.join(', ')})") if i == rng.seed % 5 && own.any? && rng.rand(2) == 0
  prepare("UPDATE dances SET semi_finals = 1 WHERE id = #{own.first}") if i == rng.seed % 5 && own.any? && rng.rand(3) == 0
end
get '/heats/limits'
kinds.first(2).each { |id| get "/dances/#{id}/heats" }
