# Making the heats: Redo, for the event as it is and then with other settings, and what's left locked or out of place.
redo_heats = -> { post '/heats/redo' }
prepare('UPDATE events SET locked = 0')
redo_heats.()
get '/categories'
# Again, now that every heat has its place.
redo_heats.()
