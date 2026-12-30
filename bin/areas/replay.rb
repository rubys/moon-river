# What was really sent to an event, as bin/from-log finds it in showcase's logs. The database is the event as it was before.
file = ENV['REPLAY'] or abort 'REPLAY names what bin/from-log wrote'
JSON.parse(File.read(file), symbolize_names: true).each do |request|
  # (Rails takes a page to go back to that's empty for one, and goes nowhere. See docs/SHOWCASE.md.)
  ask(**request.except(:at, :status), except: (%w[redirect] if request[:meth] == 'DELETE' && request[:body].match?(/(\A|&)return-to=(&|\z)/)))
end
