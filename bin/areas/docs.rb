# The documentation: every page, by its name and as its own links have it.
from = File.join(SHOWCASE, 'app/views/docs/')
back = { mask: [[' rel="home"', '']] }
Dir[File.join(from, '**/*.md')].sort.each { |file| get "/docs/#{file.delete_prefix(from).delete_suffix('.md')}", **back }
get '/docs/', **back
# (Rails sends these without what's around a page, such as its stylesheets.)
get '/docs/experimental/skating_system_algorithm.md', differs: 'a page by its file has the look of the others'
