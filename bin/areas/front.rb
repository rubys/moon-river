# The event's front page. Rails has a banner in development, and its own documentation.
event = ->(**more) { get '/', mask: [[%r{<a href="[^"]*/select" class="absolute.*?</a>}m, ''].map { |x| x.is_a?(Regexp) ? "(?m)#{x.source}" : x }, ['href="[^"]*/docs/"', 'href="DOCS"']], **more }
event.()
prepare "UPDATE judges SET present = 0 WHERE id % 2 = 0"
prepare 'UPDATE events SET assign_judges = 1, backnums = 0'
prepare "UPDATE events SET date = '2027-03-05', location = 'First line' || char(13, 10) || 'Second' WHERE id % 2 = 1 AND (SELECT count(*) FROM heats) % 2 = 1"
event.()
