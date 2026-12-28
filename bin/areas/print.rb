# What's printed: the data that Typst is given for each, and the templates, fonts and pictures.
get '/studios' # says which language the event is in
sizes = ['', '?papersize=a4']
%w[back-numbers labels guest-passes staff].each { |page| sizes.each { |size| get "/people/#{page}.typst#{size}" } }

['/heats/djlist', '/answers/report', '/tables/list', '/tables/by_studio'].each { |page| get "#{page}.typst" }
get '/people/staff.typst?sort=back'

# Heat sheets and heat books.
everybody = ids("SELECT id FROM people WHERE type IN ('Student', 'Professional') ORDER BY id")
get '/people/heats.typst'
get '/people/99999999/heats.typst'
(everybody.sample(4, random: rng) + ids('SELECT DISTINCT instructor_id FROM entries WHERE instructor_id IS NOT NULL ORDER BY 1').sample(2, random: rng) +
  ids('SELECT DISTINCT person_id FROM formations ORDER BY 1').sample(2, random: rng)).uniq.each { |id| get "/people/#{id}/heats.typst" }
ids('SELECT id FROM studios ORDER BY id').sample(4, random: rng).each { |id| get "/studios/#{id}/heats.typst" }
['', '?type=judge', '?type=emcee', '?type=judge&solos=none', '?type=judge&solos=even'].each { |type| get "/heats/book.typst#{type}" }
ids("SELECT id FROM people WHERE type = 'Judge' ORDER BY id").sample(3, random: rng).each { |id| get "/heats/book.typst?type=judge&judge=#{id}" }

# Score sheets: for all students, and people of every kind, those who were in a final among them.
get '/people/scores.typst'
get '/people/99999999/scores.typst'
(everybody.sample(4, random: rng) + ids('SELECT DISTINCT person_id FROM formations ORDER BY 1').sample(2, random: rng) + ids('SELECT DISTINCT person_id FROM scores WHERE person_id IS NOT NULL ORDER BY 1').sample(2, random: rng) +
  ids('SELECT DISTINCT e.lead_id FROM heats h JOIN entries e ON e.id = h.entry_id JOIN dances d ON d.id = h.dance_id WHERE d.semi_finals ORDER BY 1').sample(2, random: rng)).uniq.each { |id| get "/people/#{id}/scores.typst" }
ids('SELECT id FROM studios ORDER BY id').sample(4, random: rng).each { |id| get "/studios/#{id}/scores.typst" }

# Invoices. (One old event has a discount that's written into showcase.)
unless File.basename(db) == '2024-laval.sqlite3'
get '/studios/invoices.typst'
(ids('SELECT id FROM studios WHERE heat_cost IS NOT NULL OR student_heat_cost IS NOT NULL OR student_registration_cost IS NOT NULL ORDER BY id').sample(3, random: rng) +
  ids('SELECT id FROM studios ORDER BY id').sample(4, random: rng)).uniq.each { |id| get "/studios/#{id}/invoice.typst"; get "/studios/#{id}/student-invoices.typst" }
(everybody.sample(4, random: rng) + ids('SELECT person_id FROM payments UNION SELECT invoice_to_id FROM people WHERE invoice_to_id IS NOT NULL').sample(4, random: rng)).uniq.each { |id| get "/people/#{id}/invoice.typst" }
ids("SELECT id FROM people WHERE type = 'Professional' ORDER BY id").sample(4, random: rng).each { |id| get "/people/#{id}/instructor_invoice.typst" }
end

# Certificates: the form, its menu of students, and what's made from what's uploaded.
upload = lambda do |file: '%PDF-1.7 made up', type: 'application/pdf', path: '/people/certificates.typst', **fields|
  parts = fields.map { |name, value| "--edge\r\nContent-Disposition: form-data; name=\"#{name}\"\r\n\r\n#{value}\r\n" }
  parts << "--edge\r\nContent-Disposition: form-data; name=\"template\"; filename=\"a.pdf\"\r\nContent-Type: #{type}\r\n\r\n#{file}\r\n" if file
  ask meth: 'POST', path: path, type: 'multipart/form-data; boundary=edge', body: "#{parts.join}--edge--\r\n", keep: true
end
get '/people/certificates'
upload.()
ids('SELECT id FROM studios WHERE id <> 0 ORDER BY id').sample(2, random: rng).each do |id|
  json '/people/studio_list', studio_id: id.to_s
  upload.(studio_id: id, person_id: '', x: 5, y: 6, width: 70, height: 8, 'font-size': 9, 'font-color': '255 255 255', pages: 2)
  student = ids("SELECT id FROM people WHERE type = 'Student' AND studio_id = #{id} ORDER BY id").sample(1, random: rng).first
  upload.(studio_id: id, person_id: student, file: '<svg/>', type: 'image/svg+xml') if student
end
upload.(x: '', y: -4, width: 0, 'font-size': 'x', 'font-color': '1 2', person_id: 99999999)
upload.(file: nil)
upload.(file: 'hello', type: 'text/plain')
