# What's exported from the Publish page. (A .xlsx is made from the JSON, by the server or the print server.)
# An index that Rails' copy gets for the comparison (schema-check.rb), and so is in what's exported.
prepare 'CREATE INDEX IF NOT EXISTS "index_heats_on_number" ON "heats" ("number")'
%w[/event.json /judge.json /studios/labels.csv /scores/comments.csv /event.sqlite3].each { |path| get path, accept: 'text/html,*/*;q=0.8' }
