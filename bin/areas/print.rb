# What's printed: the data that Typst is given for each, and the templates, fonts and pictures.
get '/studios' # says which language the event is in
sizes = ['', '?papersize=a4']
%w[back-numbers labels].each { |page| sizes.each { |size| get "/people/#{page}.typst#{size}" } }
