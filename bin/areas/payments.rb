# What people have paid: the list, the form, saving and removing.
paid = sql('SELECT id, person_id FROM payments ORDER BY id').map { |r| r.map(&:to_i) }
payers = paid.map(&:last).uniq
others = ids("SELECT id FROM people WHERE id <> 0 AND type IN ('Student', 'Professional') ORDER BY id") - payers
who = [*payers.sample(4, random: rng), *others.sample(2, random: rng)]
who.each { |id| get "/people/#{id}/payments"; get "/people/#{id}/payments/new" }
some = paid.sample(6, random: rng)
some.each { |id, person| get "/people/#{person}/payments/#{id}/edit" }
get '/people/99999999/payments'
get '/people/99999999/payments/new'

fields = ->(**more) { { 'payment[person_id]' => '1', 'payment[amount]' => '100', 'payment[date]' => '2025-03-07', 'payment[comment]' => '' }.transform_keys(&:to_s).merge(more) }
who.first(2).push(*who.last(1)).uniq.each do |person|
  list = "/people/#{person}/payments"
  post list, **fields.()
  post list, **fields.('payment[amount]' => '1234.5', 'payment[date]' => '2024-12-31', 'payment[comment]' => "Check & <cash> \"12\"\r\nand a second line that goes on")
  post list, **fields.('payment[amount]' => '-20.25', 'payment[comment]' => 'é' * 51)
  post list, **fields.('payment[amount]' => ' 1e3 ', 'payment[comment]' => 'x' * 50)
  ['', 'abc', '$5', '1,000', '0x1A', '5 dollars', '--5'].each { |amount| post list, **fields.('payment[amount]' => amount, 'payment[comment]' => 'Kept') }
  ['', 'bad', '2026-02-30'].each { |date| post list, **fields.('payment[date]' => date) }
  post list, **fields.('payment[amount]' => '', 'payment[date]' => '')
  post list
  get list
  # The ones just made are the next ones there are.
  post "#{list}/99999999", **fields.(), '_method' => 'patch'
end
some.first(4).each_with_index do |(id, person), i|
  one = "/people/#{person}/payments/#{id}"
  post one, **fields.('payment[amount]' => "#{i}.75"), '_method' => 'patch'
  post one, **fields.('payment[amount]' => 'none', 'payment[date]' => ''), '_method' => 'patch'
  post one, 'payment[comment]' => 'Only this', '_method' => 'patch'
  get "#{one}/edit"
  get "/people/#{person}/payments"
end
# Somebody else's.
if some.any? && others.any?
  get "/people/#{others[0]}/payments/#{some[0][0]}/edit"
  post "/people/#{others[0]}/payments/#{some[0][0]}", **fields.(), '_method' => 'patch'
  post "/people/#{others[0]}/payments/#{some[0][0]}", '_method' => 'delete'
end
paid.sample(3, random: rng).each { |id, person| post "/people/#{person}/payments/#{id}", '_method' => 'delete'; get "/people/#{person}/payments" }
post "/people/#{who[0]}/payments/99999999", '_method' => 'delete' if who.any?
