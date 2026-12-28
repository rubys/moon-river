# The Publish page, what it saves as it's changed, the QR code for the public heats, and what people answered.
event = sql('SELECT id FROM events').flatten.first
all = -> { get '/event/publish'; get '/event/qrcode'; get '/answers' }
all.()
get '/public/heats?q=an'
get '/public/heats?search=An%26'
# (Rails saves nothing of an event whose counter has an old kind of file.)
return if sql("SELECT 1 FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = blob_id WHERE a.record_type = 'Event' AND content_type NOT LIKE 'image/%' AND content_type NOT LIKE 'video/%' UNION SELECT 1 FROM active_storage_blobs WHERE content_type = 'image/vnd.adobe.photoshop'").any?
save = ->(**fields) { post "/event/#{event}", '_method' => 'patch', **fields.to_h { |k, v| ["event[#{k}]", v.to_s] } }
save.(font_family: 'Verdana', font_size: '85%', include_times: 0, print_studio_heats: 1)
get '/event/publish'
save.(font_family: 'Times New Roman, Times', font_size: '', include_times: 1, print_studio_heats: 0)
prepare "UPDATE events SET judge_comments = 1, assign_judges = 1, backnums = #{rng.rand(2)}"
prepare 'UPDATE events SET theme = \'Rock & "Roll"\' WHERE theme IS NULL'
get '/event/publish'
get '/people/staff.typst'
# The heats that anyone may see: with and without times, another order of names, and a heat on the floor.
get '/public/heats'
number = sql('SELECT number FROM heats WHERE number > 0 ORDER BY number').flatten.uniq.sample(1, random: rng).first
post "/event/start_heat?heat=#{number.to_i}" if number
save.(font_size: '100%', include_times: 0)
get '/public/heats'
save.(font_size: '100%', include_times: 1)
get '/public/heats'
