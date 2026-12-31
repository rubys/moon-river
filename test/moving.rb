# The model of moving an event (models/moving.qnt): its rules hold, what it's about does happen, and without any one of its safeguards a rule is broken.
require 'etc'; require 'tempfile'
HERE = File.expand_path('..', __dir__); MODEL = File.read("#{HERE}/models/moving.qnt")
def look(limits, rule: 'rules', model: MODEL)
  Tempfile.create('moving') { |f| f.write(model); f.flush
    out = IO.popen({ 'MODEL' => f.path, 'RULE' => rule }, ["#{HERE}/bin/model", *limits.map(&:to_s)], err: %i[child out], &:read)
    [$?.success? ? :held : out.include?('found a counterexample') ? :broken : :failed, out] }
end
checks = [[2, 4, 1, 2], [1, 5, 1, 1], [1, 7, 0, 1]].map { |limits| ["the rules, to #{limits.join(' ')}", :held, { limits: }] }
# (These are broken when it's seen to happen.)
{ 'moved' => [1, 4, 0, 1], 'moved_back' => [1, 7, 0, 1], 'came_late' => [2, 4, 0, 1], 'two_places' => [1, 4, 0, 1] }.each { |what, limits| checks << ["#{what} happens", :broken, { limits:, rule: "not(#{what})" }] }
[['an old answer is believed', 'if (answer.said.version > d.told.version)', 'if (true)', [1, 4, 1, 2]],
 ['a report of an earlier move is taken', ' and admin.version == report.version)', ')', [2, 7, 0, 1]],
 ['a host is ready for a move that was cancelled', ' and admin.next == report.turn)', ')', [1, 7, 0, 1]],
 ["what hasn't been sent is written over", 'd.turn != d.told.next, not(d.unsent),', 'd.turn != d.told.next,', [2, 7, 0, 1]],
 ["it opens with another copy than it's told", 'disk.turn == disk.told.turn and disk.from == disk.told.from', 'disk.turn == disk.told.turn', [2, 4, 1, 1]],
 ["the owner says it's closed before everything's sent", "d.told.final == NONE,\n      not(d.unsent),", "d.told.final == NONE,", [1, 4, 0, 1]],
 ['the owner goes on taking changes', ' and disk.told.to == NOBODY', '', [1, 4, 0, 1]],
 ['the new host takes any copy', 'cloud.filter(c => c == d.told.final)', 'if (d.told.final == NONE) Set() else cloud', [1, 4, 0, 1]],
 ['each host has one folder', 'next: admin.version + 1, forced', 'next: if (there == "A") 1 else 2, forced', [1, 7, 0, 1]]].each do |what, from, to, limits|
  raise "not once in the model: #{from}" unless MODEL.scan(from).size == 1
  checks << ["#{what}: a rule is broken", :broken, { limits:, model: MODEL.sub(from) { to } }]
end
waiting = Queue.new; checks.each { |c| waiting << c }; waiting.close; bad = 0; lock = Mutex.new
# Each has a program or two of its own, which use several processors.
Array.new([Etc.nprocessors / 4, 1].max) { Thread.new { while (what, want, how = waiting.pop)
  got, out = look(how[:limits], **how.slice(:rule, :model))
  lock.synchronize { puts "#{got == want ? 'ok  ' : 'FAIL'} #{what}#{" (#{out[/[\d]+ distinct states/]})" if got == :held}"; $stdout.flush; next if got == want; bad += 1; puts "  it was #{got}", out.lines.last(30) }
end } }.each(&:join)
exit(bad.zero? ? 0 : 1)
