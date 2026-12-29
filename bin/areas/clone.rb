# Starting an event from another: the page that asks, and all of it, or parts, copied over what's here.
# (Rails saves nothing of an event whose counter has an old kind of file.)
return if sql("SELECT 1 FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = blob_id WHERE a.record_type = 'Event' AND content_type NOT LIKE 'image/%' AND content_type NOT LIKE 'video/%' UNION SELECT 1 FROM active_storage_blobs WHERE content_type = 'image/vnd.adobe.photoshop'").any?
# What Rails can't copy, or gets wrong: people at tables, or whom someone else pays for, which end in an error; studios' pairs and the level that solos start with, which it
# forgets; two people whose names only differ in their spaces, of whom it leaves one out without a word; and when the event was made, which it takes from the other.
source = other(<<~SQL)
  UPDATE people SET table_id = NULL, invoice_to_id = NULL; DELETE FROM studio_pairs; UPDATE people SET name = trim(name) || ' ' || id WHERE EXISTS (SELECT 1 FROM people o WHERE o.id < people.id AND o.type = people.type AND replace(o.name, ' ', '') = replace(people.name, ' ', '')); UPDATE events SET solo_level_id = NULL, updated_at = '2001-01-01', created_at = '#{sql('SELECT created_at FROM events').flatten.first}'; UPDATE events SET partnerless_entries = 0
SQL
all = %w[settings dances agenda packages studios people ages levels]
clone = ->(what) { post '/event/clone', source: source, **all.to_h { |t| [t, what.include?(t) ? 1 : 0] } }
# (Rails has the events here from a file that's older than the index.)
get '/event/clone', mask: [['(?m)(<select[^>]*>).*?</select>', '\1</select>']]
summary = -> { get '/event/summary', ties: '(?m)(Heats, by Studio</h2>\s*<ul[^>]*>)(.*?)</ul>' }
clone.(%w[packages])
summary.()
clone.(all - %w[packages])
%w[/people /studios /dances /categories].each { |page| get page }
get '/event/settings?tab=Options', mask: [['href="[^"]*/docs/', 'href="DOCS/']]
clone.(all)
%w[/people /studios /dances /categories /billables].each { |page| get page }
summary.()
