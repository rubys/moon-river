# What bin/from-log makes of a log that's made up: lines out of order, two messages in one, and things that anyone could have put there.
require 'json'; require 'open3'; require 'tempfile'; require 'uri'
here = File.expand_path('..', __dir__); $bad = 0
def is(what, got, want) = (puts "#{got == want ? 'ok  ' : 'FAIL'} #{what} -> #{got.inspect}#{" (wanted #{want.inspect})" if got != want}"; $bad += 1 if got != want)
say = lambda { |at, id, message, tenant = '2027-alpha-ball'| JSON.generate('@timestamp' => "2027-03-05T10:00:0#{at}Z", message: message, source: 'rails', tenant: tenant, request_id: id) }
ask = lambda { |at, id, meth, path, of, as, sent, tenant = '2027-alpha-ball'| [say.(at, id, "Started #{meth} \"/showcase/2027/alpha/ball#{path}\" for ::1 at 2027", tenant), say.(at, id, "Processing by #{of} as #{as}", tenant),
  say.(at, id, "  Parameters: #{sent.inspect}", tenant), say.(at, id, 'Completed 200 OK in 1ms', tenant)] }
odd = "a \"quote\", a \\ and \#{1 + 1}\n\u00e9 \u{1f483} => {}"
second = ask.(2, 'b', 'POST', '/scores/7/post', 'ScoresController#post', '*/*', { 'heat' => 3, 'comments' => odd, 'judge' => '7', 'score' => { 'comments' => odd } })
first = ask.(1, 'a', 'PATCH', '/heats/9', 'HeatsController#update', 'TURBO_STREAM', { 'authenticity_token' => '[FILTERED]', 'heat' => { 'number' => '2', 'days' => %w[1 2], 'solo' => nil }, 'id' => '9' })
lines = [*second, *first, *ask.(3, 'c, not 2027-alpha-ball', 'POST', '/scores/7/post', 'ScoresController#post', '*/*', { 'heat' => 4 }, '2027-beta'), *ask.(4, 'd', 'GET', '/heats', 'HeatsController#index', 'HTML', {}),
  *ask.(5, 'e', 'POST', '/dances/agenda', 'DancesController#agenda', '*/*', { 'id' => '12', 'solo' => true, 'dance' => { 'id' => '12' } }), say.(6, 'f', 'Started POST "/showcase/2027/alpha/ball/scores/8/post" for ::1 at 2027')]
Tempfile.create('log') do |f|
  # (Two in a line, and one with something after it.)
  f.puts "2027 [m] iad [info] #{lines[0]}#{lines[1]}", *lines[2..].map { |l| "2027 [m] iad [info] #{l}time=1 level=INFO message=\"<b>\"" }; f.flush
  out, err, = Open3.capture3(File.join(here, 'bin/from-log'), '2027-alpha-ball', f.path)
  asked = JSON.parse(out)
  is 'in the order they were sent, without what only looked, or another event\'s', asked.map { |r| "#{r['meth']} #{r['path']}" }, ['PATCH /heats/9', 'POST /scores/7/post', 'POST /dances/agenda']
  is 'a form, as a form', URI.decode_www_form(asked[0]['body']), [['heat[number]', '2'], ['heat[days][]', '1'], ['heat[days][]', '2'], ['heat[solo]', '']]
  is 'what a script sent, once, and as it was typed', JSON.parse(asked[1]['body']), { 'heat' => 3, 'comments' => odd, 'judge' => '7' }
  is "an id that isn't in the address", JSON.parse(asked[2]['body']), { 'id' => '12', 'solo' => true }
  is 'one that the log has too little of is told of', err[/1 that the log.*/], "1 that the log doesn't say more of: POST /showcase/2027/alpha/ball/scores/8/post"
end
exit($bad.zero? ? 0 : 1)
