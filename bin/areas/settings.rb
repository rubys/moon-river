# The settings at the bottom of the agenda's page, which make the heats again when they go by one that's changed, that page's own Redo, and
# what a page from before the agenda was locked can still ask for.
# (Rails saves nothing of an event whose counter has an old kind of file.)
return if sql("SELECT 1 FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = blob_id WHERE a.record_type = 'Event' AND content_type NOT LIKE 'image/%' AND content_type NOT LIKE 'video/%' UNION SELECT 1 FROM active_storage_blobs WHERE content_type = 'image/vnd.adobe.photoshop'").any?
event, levels, ages = sql('SELECT id, (SELECT count(*) FROM levels), (SELECT count(*) FROM ages) FROM events').first
save = ->(**fields) { post "/event/#{event}", '_method' => 'patch', 'tab' => 'Categories', **fields.to_h { |k, v| ["event[#{k}]", v.to_s] } }
page = -> { get '/categories?settings=on' }
prepare('UPDATE events SET locked = 0')
post '/categories/redo'
page.()
# Only the times: the heats stay.
save.(heat_length: 75, solo_length: 180)
page.()
save.(heat_length: '', solo_length: '')
save.(heat_length: ' 90 ', solo_length: '120.7', dance_limit: 0)
page.()
save.(heat_length: 90, dance_limit: 3)
get '/heats'
# One that they go by, and then as it is.
size = [2, 3, 5, 8, 11].sample(random: rng)
2.times { save.(max_heat_size: size) }
page.()
save.(max_heat_size: size + 1, heat_range_level: rng.rand(levels.to_i), heat_range_age: rng.rand(ages.to_i), heat_range_cat: rng.rand(2), heat_length: 100, solo_length: '', dance_limit: '')
page.()
save.(max_heat_size: '')
save.(heat_range_cat: rng.rand(2), heat_range_level: 0)
get '/heats'
post '/categories/toggle_lock'
page.()
save.(heat_length: 80, solo_length: 130)
save.(heat_length: 80, max_heat_size: size + 3, heat_range_level: 1)
%w[/heats/redo /categories/redo /heats/undo /heats/clean /heats/renumber].each { |path| post path }
page.()
