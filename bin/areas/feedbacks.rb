# The buttons that judges have for feedback.
own = sql('SELECT "order", value, abbr FROM feedbacks ORDER BY "order"')
page = '/feedbacks'
# A stray bracket.
bracket = [['>>Reset open', '>Reset open']]
# Where an event has none Rails starts from names that aren't quite those that judges have.
names = { mask: [['value="Dance &amp; Frame"', 'value="Dance Frame"'], ['<span>Dance &amp; Frame</span>', '<span>Dance Frame</span>'], ['value="Style"', 'value="Styling"'], ['<span>Style</span>', '<span>Styling</span>'],
                 # Its links are under a slash.
                 ['(class="appearance-none [^"]*?)\\s+"', '\\1"']] }
# (Rails leaves out one that has no abbreviation, so that it can't be given one.)
bare = own.any? { |o| o[2].strip.empty? } ? { differs: 'a button without an abbreviation' } : {}
get page, **names, **bare
get '/event/settings?tab=Advanced', mask: bracket
own = [%w[1 Frame F], %w[2 Posture P], ['3', 'Lead/Follow', 'LF'], %w[4 Timing T], %w[6 Styling S]] if own.empty?
last = own.map { |o| o[0].to_i }.max
said = own.to_h { |o| [o[0], o[1]] }
# As it is, then with one renamed, one added and one removed.
post "#{page}/update_values", **said
get page, **names, **bare
said = said.merge(own[0][0] => 'Head & Shoulders', (last + 1).to_s => ' Rise <& Fall>')
post "#{page}/update_values", **said
get page, **names, **bare
post "#{page}/update_values", **said, own[-1][0] => ' ' if own.length > 2
get page, **names, **bare
# Abbreviations, two of them the same.
post "#{page}/update_abbrs", own[0][0] => 'X', own[1][0] => 'X'
get page, **names, **bare
post "#{page}/update_abbrs", own[0][0] => 'HS', own[1][0] => 'é <b>'
get page, **names, **bare
# Moved down, up, past the last, onto itself, and from and to nowhere.
places = [own[0][0], own[1][0], (last + 1).to_s]
[[places[0], places[1]], [places[2], places[0]], [places[0], (last / 5 * 5 + 5).to_s], [places[1], places[1]], ['999', places[0]], [places[0], '999'], ['', '']].each { |source, target| json "#{page}/drop", source: source, target: target, id: 'buttons', shift: false }
post "#{page}/drop", source: places[1], target: places[0]
get page, **names, **bare
# In lower case, so without an abbreviation until it's given one.
post "#{page}/update_values", (last + 1).to_s => 'smile'
get page, differs: 'a button without an abbreviation'
post "#{page}/update_abbrs", (last + 1).to_s => 'SM'
get page, **names, **bare
get '/event/settings?tab=Advanced', mask: bracket
post "#{page}/reset"
get page, **names
