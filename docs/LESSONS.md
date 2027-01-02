# Lessons

What each phase showed, good and bad.

## Phase 1: foundation, and studios (December 2026)

**Verdict: go on.** Forms, validations, uploads and logins all work, and studios match Rails. The
port is longer than the Rails code, though, and the first job of the next phase is to fix the cause.

### Size

Lines without blanks and comments, for the same actions and pages, after `moon fmt`:

| | Rails | Here |
|---|---|---|
| Model and actions | 149 | 502 |
| Views | 325 | 255 |
| Together | 474 | 757 |

- The views come out about the same: they're the same HTML, and invoice columns that belong to a
  later phase are left out.
- The logic is over three times as long. Some of it is what Active Record does unseen, some is the
  formatter's one-item lines, and much is a table's columns written out four times: the struct, the
  column list, reading a row and writing one. A generator that reads `db/schema.rb` would remove that,
  and with 36 tables to go it's worth making before anything else.
- The framework and shared parts are about 1,750 lines once, not per area. The offline half is 750 more.

### What worked

- **Comparing with Rails finds what reading the code doesn't.** Examples: a solo's attachment goes
  when the solo does, although the model says `dependent: false`; names are trimmed when they're
  looked up, not only when saved; the "override" box does nothing for a new studio.
- **The sample was nearly enough.** It passed when 2 of the 545 events it could stand for still
  differed, both over names with stray spaces. The feature is in the sample now. The rule stands: the
  sample to move on, all of them to finish.
- **Properties caught a bug in a fix as it was made.** Uploading without holding up the page looked
  right and passed by hand. The property test found, in 55 tries, that a score given, sent, and cleared
  before the answer came would come back. The same happened if the answer was lost. From reading
  it, Red Ballroom's `worker/js/sw.js` does this too: `replaceCopy` applies changes measured against
  the copy from before the upload. That hasn't been run.
- **Templates close to ERB** make views quick to port, and escaping by type means forgetting to escape
  doesn't compile.
- **One process for Rails** (boot once, then fork for each database) compares 25 events in 15 seconds.

### What didn't

- **The first comparison passed and meant nothing**: the harness dropped every form's fields, and
  both apps refused the requests alike. It now fails if no write was accepted.
- MoonBit's `String::to_lower` only knows ASCII, and `compare` puts shorter strings first. Names are
  sorted with a table made from Ruby, and `lexical_compare`.
- Common words are reserved: `with`, `readonly`, `member`, `package`, `local`, `resume`.
- Nothing in MoonBit's libraries failed, but this used one connection and few requests at a time.
  Behaviour under load hasn't been tested.

## Phase 2: judging (December 2026)

**Verdict: go on.** A judge can do everything they do in showcase, except recordings, and with or without a
network. All 545 usable live events match Rails, from the server and from the browser's build, and it's been
used on a real iPad. Not shown yet: a real event, with several judges at once and hours of use.

- The port had found 13 bugs in showcase by then. Twelve are fixed there; the last, the error log that goes round without a
  network, isn't.

- **Decided:** a judge who enters the same score again means it. The copy in their browser remembers,
  and sends it, so it survives someone else changing or deleting it. A property covers it, with the
  second entry before an upload, during one, and before a restart.
- `bin/rows` writes a type for each table from `db/schema.rb`, and finding, inserting and updating are
  written once. Studios' model and actions went from 502 lines to 407. What's left is mostly the form
  and queries, so Rails is still much shorter there.
- **The heat page** matched Rails on 18 of the 26 sample databases the first time it ran. The sample then
  got 16 features for the hard cases (rotating ballrooms, semi-finals, several competitions at once, each
  way of scoring). It matched, and all live events still found 34 that didn't: mostly ties, repeated
  scores and two solos under one number. The sample is for moving on; only all of them is an answer.
- Ballrooms are 563 lines, checked only by comparing with Rails. Nothing but an oracle would
  have shown that couples were in the wrong room.
- `bin/test` compared three areas on the same copies, and the first one removes studios, with their judges.
  Most of the judging pages were then 404 in both apps, which matched. Each area now has its own copies.
  Look at the counts, not only at "match".
- **Saving scores** matched on 26 of 30 sample events the first time, and all of them after two fixes. The
  events differ too little in their settings to meet every way of scoring, so that comparison changes the
  settings in its copies. That's how it found that showcase leaves out a student.
- Two areas on the same copies went wrong again, now because one changes settings. One area at a time.
- Comparing answers doesn't show that the page works: the scripts copied here were from an older build than
  the pages. A browser test drags, types and clicks, then looks in the database. `bin/assets` builds them.
- **Callbacks and the counter** took one pass, and the sample found the one difference that mattered: the page
  asks for itself again with an empty body that it says is JSON, which was refused here (400). Nobody would
  have seen an error, only a page that didn't update. A test through the real Navigator now covers it.
- Most of what all live events added was in the names of pictures and formations. All of it was showcase's.
- **Scoring without a network** is where one set of code pays: no judging page was written twice. The browser runs
  the same pages on a copy of the tables, and every page and saved score matched Rails the first time it was
  compared, on the sample and then on all live events. What was left was the shell around it.
- That comparison only shows that the answers are right. Timing it showed that finding what a judge had changed took
  half a second on the largest event, at every tap, for want of an index. It takes 3 ms now.
- Trying it in Safari's engine found two things Chromium didn't show: a page that a worker stands before isn't asked for a
  password, and showcase's error log goes round without end when there's no network.
- Putting it behind the proxy it would really have found what no test did: Apache drops a header from replies that
  say nothing's new, so browsers fetched their setup again and again. The test's own proxy drops it now, too.
- MoonBit writes 64-bit integers as strings in JSON it derives, which showcase would have refused. JSON that
  another program reads is written by hand.
- The compiler caught missing imports and wrong types, but none of the differences above: those were wrong
  readings of what Rails does.

## Phase 3: entry data (December 2026)

**Verdict: go on.** People, entries, solos, formations, multi-dances, dances, the agenda, prices and payments can all be entered and changed here, and every live event that can be
compared matches showcase, once showcase had the fixes below. Not shown: these pages in use at a real event, or making the heats, which is the next phase.

- **It found 62 things to fix in showcase**, all of them fixed there now. Many lost something without saying so, by saving a form that nobody had changed. That's the
  strongest result so far, and it came from the checks more than from the language: comparing, saving untouched, changing every field, and choosing at random.
- The compiler's part was to make a change safe: a new column, argument or case was followed everywhere before anything ran. It never found a wrong reading of Rails.
- **The logic is still far longer**: about 9,700 lines without blanks and comments, where Rails has 4,100 in the same controllers and models, some of them for pages that aren't here yet.
  Part of that is the formatter, and part is what Rails does unseen, now written out. It's the cost to weigh at the end.
- What took the most time was deciding what showcase means to do where it does something odd, not writing it. That's why the fixes went to showcase first.


- **People** are the largest area so far that isn't judging. Lists matched on 19 of 35 sample events the first time, the form
  on none (one attribute) and a person's page on 32. The sample then needed two or three rounds each.
- Showcase's form clears what it doesn't show, and saves some things when the rest is refused. None of that is written
  down there. It's in this code as comments, which is what the next reader will need.
- **Comparing who may see what found the most serious bug yet**, and only because the answers here came from reading what the
  code says it allows. A port made to match every answer would have copied it. Where the two differ, find out which is right.
  It's fixed in showcase (cf49b1d6), and the two now agree.
- Bugs that lose data don't show in a comparison, as both lose it. Two were found by reading, then shown in Rails by sending
  the form back as the browser would. The comparison sent options that the real form leaves out, so it missed one.
- A browser test that waits for "no network activity" doesn't wait at all once a page has loaded, and blamed the app.
- All 545 usable live events were then compared, and 10 differed that the sample hadn't shown. One was wrong here: someone new has
  id 0 until they're saved, which is also Nobody's id. The rest were old rows that Rails can't save or show, and one request the
  comparison sent that no form would.
- **Entries** are where the comparison stopped being enough. It said that the answers matched while both sides were deleting
  solos. What found the rest was a check that doesn't ask Rails anything: open each form, send back what a browser would, and see that
  nothing in the event is different (`bin/unchanged`). It saves 4,285 entries in 15 seconds, and found four ways to lose or change something that
  nobody had seen by reading. Every form should have this from the start, before it's compared.
- With bugs like that the oracle is wrong, and marking each difference as meant could have hidden real ones. Fixing a copy of showcase and comparing with that kept every row checked.
- The browser test found one more, in a script that's older than the port, by pressing Tab. All of them are fixed in showcase (382c94a9 to 7e8d907c).
- The sample matched, and then 48 of 545 live events didn't. Most were pages Rails can't draw, or that said something it had since put back.
  Three causes were here: which mistake is said first, the order of two headings, and boxes that the form hadn't sent.
- `bin/unchanged` over every live event (47,000 forms, two minutes) then found what neither the sample nor the comparison had: heats scratched
  in two events, and a form of this app's own, where Rails answers 500, that would have emptied an entry. An error is better than a page that
  does harm. Its first run listed only 60 lines, which hid that. Count what's left out, and say so.
- **Solos** started from the other end: before any of it was written, a script saved every live solo untouched in Rails, on copies. It took
  14 seconds and found that 1,049 of 7,006 changed. The port was then written not to. 19 of 35 sample events matched at the first
  comparison, and most of the rest differed where they were meant to. With the same fixes in a copy of showcase, all of them matched after two rounds.
- The entry form's rules (keep what's there, even if it's no longer offered) came along for nothing, as a solo's form is made of it. In showcase the two
  forms share a template but not those rules, so the fixes for entries didn't reach solos.
- A test that passes without the fix proves nothing. Of 17 new ones for showcase, 3 did at first. Run them against the code from before.
- The untouched save is still the better check: it found five solos whose dance changed in both apps, with every page and row the same.
- All of the sample matched, and 41 of 545 live events then didn't. Two causes were here (a category listed twice, and one chosen too soon) and two in
  the fixes for showcase, so what's changed in the oracle needs checking as much as the port does. One was a bug nobody had seen, that puts Nobody in place of a
  student. The comparison of entries had met it, and skipped it as a page that Rails can't draw.
- **Formations** are a solo's form with more people, 250 lines here. The untouched save in Rails, done first, said that 31 of 429 change, which was true and missed the
  worst bug in the port so far. It opened each form without saying for whom, as some lists do. The browser test clicked Edit on a dancer's page, and that one form
  came back with another couple. Asked the same way, Rails changed 185. **Open a form in every way that something links to it**: look for the links, don't assume them.
- The page's own script changes forms too. All 429 were opened in Chromium, comparing what would be sent before and after it ran (13 seconds). One differed, and
  only the script did it.
- **Multi-dances** passed the untouched save with small faults, and the serious one wasn't in the form at all. It was in the menus beside it, which save as soon as
  something's chosen. A script chose from them at random in Rails, over 136 live events, and after each choice counted the heats and the couples in each part. Heats were deleted
  in about 50 of the runs. **Where a page acts at once, choose at random from what it offers, and check what must stay true.** Neither reading nor saving untouched showed it.
- The same choices, kept and sent to both apps, then compared every row. That found two faults in the fixes themselves (parts made for nobody, and
  parts with nobody in them that took in everybody) and one more in showcase (a phone's menu).
- The comparison of who may do what found a request that the page never offers to the person who could send it. Ask about requests, not pages.
- One fix was for a bug that wasn't there: its test passed without the fix. It was taken out.
- The sample matched, and 12 of 545 live events then didn't. Four causes: two in what the comparison asked, one in a fix, and one more bug in showcase.
- **Dances** matched on almost everything at the first comparison: 590 lines, and what differed was the area's own requests. The untouched save changed nothing in 15,868 dances,
  and so said nothing of the worst of it, a price that's never saved. **Change every field and look at what was kept.** The data said so too: a field offered in 192 events that not one has filled in.
- Counting what's odd in the live events, before writing anything, took a minute and pointed at three of the seven bugs: copies without their dance, heats counted twice, and prices nobody has.
- The links again: lists of solos open a dance's form for a dance that no list shows.
- **Categories** started with all three checks that earlier areas had taught, before anything was written: every category saved untouched in Rails (325 heats dropped off the
  agenda, 895 moved), every field changed, and what's odd in the data counted. They gave most of the 13 fixes, and the last few came from switching each category's settings on and
  off again, and removing it, 9,945 times on copies. **Ask of each what must stay true: here, that no heat is ever gone.** A save that fails is safe, but it's a bug too.
- The worst was again beside the form: "Remove this category", on the page for a part, sent the part's number as if it were a category's.
- The sample matched at the third comparison, and six of 545 live events then didn't. One was wrong here (times go by name, and two categories had the same one), and fixing it broke
  a sample event that had matched. Rerun the sample after every fix, not only what the fix was for. The others were events whose year was mistyped, or that Rails says it locked and didn't.
- A mistyped year made pages of 740,000 lines in Rails, and comparing those took most of the run's 18 minutes. When a check gets slow, find out why: it may be something users wait for too.
- The comparison ran in the Mac's time zone and differed by an hour on the night the clocks change. It now runs in UTC, as Fly does.
- Comparing with showcase itself, once the fixes were in it, found what no full run could: a new copy of showcase lacks `db/deployed-showcases.yml`, which isn't in git, and
  without it Rails takes every event for American. So the full runs against copies hadn't tried any other language, and a French Canadian agenda had the wrong clock.
  `bin/compare` now refuses such a copy. **An oracle that falls back quietly can agree with you for the wrong reason.** Check that it's set up as the real one is.
- **Prices** (packages, options, questions, discounts) were probed first in Rails over every live event: each form saved as it is, then every field changed, then each thing removed, with the
  total of every studio's invoice before and after. No untouched save changed an invoice. Changing one field at a time found most of the eight bugs.
- The comparison itself had a trap that caught three areas: their variables were the script's own, so a variable called `name` or `mine` in an area sent the server to the wrong folder.
  Areas now have a scope of their own. Fix the tool the second time, not the fourth.
- An exact comparison finds what no test looks for: a label tied to a button that doesn't exist, in Rails, showed up as one letter's case.
- What's charged was read beside the forms that set it. An invoice uses an age's price for heats for its solos and multi-dances too, and the prices entered for those are never used.
  That changes what people pay, so it was asked about, not just fixed. Then every live event's invoices were compared before and after: only the three that had such heats changed.
- **Payments** are the smallest area, 200 lines, and Rails' form had nothing wrong with it: all 213 live payments save unchanged. The bug was one step on, on the invoice that uses them.
  **Follow what's saved to where it's read.** Prices had taught the same.

## Phase 4: scheduling (December 2026)

**Verdict: go on.** The heats of a whole event can be made here, moved, renumbered, undone and changed, the limits are checked, and everybody is seated: for every live event that can be compared, the same as
showcase does it, once showcase had the fixes below. The plan called this the hardest to match, as ties go by Ruby's sort. It wasn't: the ties were settled in showcase first, and both parts that
decide for everybody agreed at the first comparison. Not shown: any of it in use while an event is being put together, or assigning judges, which is still showcase's.

- **It found 58 more things to fix in showcase.** Here they came less from comparing than from asking Rails questions before writing anything: is the answer the same twice, what must always hold, does a
  reload show the same, what does saving untouched change?
- **The code is about a quarter longer than Rails'**: 4,750 lines without blanks and comments, for 3,800 in the same controllers, models and concerns (some of them for pages that aren't here yet).
  For forms it was more than twice as long. Rails does much for a form and nothing for a scheduler, so this is where the languages are closest.
- What a language that checks more is worth shows best here. Making heats and seating people are functions of plain values that can be tried on thousands of random events, and
  changing one is followed up by the compiler. None of that is why the answers were right the first time, though: that was reading and questioning showcase's.

**Redo** makes the heats of a whole event, and there's no form or page to compare: what counts is the schedule. So it started with questions about Rails, asked of
copies of every live event.

- **Is the answer the same twice?** In three of the five orders of heats, yes. The other two shuffle, or give a random rank. The comparison has both apps shuffle in one fixed way, which
  moves things rather than leaving them as they are, so all five are compared heat by heat.
- **What must always hold?** Nobody in two heats at once, nobody lost, nobody with someone they avoid, heats within their size, locked categories left as they are. Outside
  the locked categories, nobody was ever in two heats at once. The rest of the rules each had a way to fail, and that found most of the ten bugs fixed in showcase:
  whether two people who avoid each other were kept apart depended on who came first; a locked category's later parts, and its multi-dances, were made anew; and a heat could
  be over its size in three ways, one of which only some shuffles show. **With anything random, check many runs, not one.**
- **Does the order of what's equal matter?** Sorting every tie the other way changed the schedule in nine events, and a Mac and Linux break ties differently.
- One list held the ids of dances and was looked up by their order numbers. It mattered in one event in all these years. With the right numbers, or without the list, the others
  come out the same, so it's gone.
- Rails works out who's in which ballroom, and means to save it, but never does: by then the heats it checks already have one. Every page works it out again,
  so nothing's wrong that anyone could see. Here it isn't saved either.
- The port matched at the first comparison: the sample, and then all 545 live events. Every rule had been read, questioned and tried by then.
  So the comparison was tried against showcase without the fixes, to see it fail.
- Random settings (another order, limits, locks, parts, people who come late) found what the events' own didn't: Redo stopped halfway in two events when an old entry wouldn't be
  accepted today.
- A comparison can't see a mistake that both apps make, so the rules are also a test of their own, over 2,000 random schedules. **When what you compare with has been wrong, check the rules too.**

**The agenda's heats** (the page, and moving, renumbering, undoing, scratching and scheduling late) were asked about in Rails before any of it was written, on copies of every live event.

- **After every action, compare what's shown with what a reload shows.** Four of the bugs were in that difference: columns gone, dances repeated, buttons multiplied, or the wrong section sent.
- One count got worse with a fix, and that was worth an hour: heats matched the agenda's parts in more events, but in one event no longer at all. The cause was older, and in another file.
- A test that failed one time in three showed the oldest bug here. The judge with the fewest couples was looked up in a way that finds none, so since 2024 it had been anyone. Two judges
  make that right half of the time. **Don't rerun a test that fails now and then until you know why.**
- The browser test found what neither the comparison nor the probe could, as both apps had it: a fix that made a move change the solos' order, and an Undo that didn't. **When a fix makes an action change more,
  look for what takes the action back.**
- A live update was counted with the wrong request once in a run of everything, as the comparison gave it only 50 ms to come. It looked like a bug in the app. **What waits a fixed time
  should wait for what's expected, and give up late.**

**The agenda's settings** took little, as Redo and the form were there. What was wrong in showcase wasn't in the form, but in what a page can still ask for after somebody else has changed things:
locking only hid buttons. **For every button that's sometimes hidden or disabled, ask what the server does when it's pressed anyway.** A comparison doesn't ask unless an area is written to.

- The number of tests that ran was the only sign that the fixes had been built on yesterday's showcase: 20 were missing, and all passed. **Read how many ran, not just that none failed.**

**The form for a heat** is one small page, and in showcase two of three heats were changed by saving it untouched.

- That check was asked of Rails first, over 63,552 forms in every live event, and it found most of the eight bugs. The rest came from asking what each field does when it's changed.
- A form that's shown again after a mistake is a page too. Three differences were only there, and an area only sees them if it makes the mistakes that people make: a missing instructor, not
  a level that doesn't exist.
- The question before removing a heat was in the page, and the comparison would have been content with it. A browser never asked it. **What a page says it does has to be tried in a browser.**
- A test failed twice because of what it set up, not what it tested. Both times the app was right.

**The limits page** was read beside what refuses a heat, and the two don't have the same rule. A comparison can't say so, as the page is the same in both apps. Which one is right isn't a
question for the code, so it was counted in the live events and asked. Making them one
found a third thing, which neither the comparison nor the first reading had: an entry could go past the limit one heat at a time. **When two places answer the same question, compare them with each other too.**
- What's shown after a refusal had the worst of it: a form for the right entry with the wrong person in it, and heats saved that the page said weren't. **Refuse something with other things beside it, then look at what was
  saved, and at what saving the form that comes back would do.**

**Tables** are used by 22 live events, and seating people is the only thing here besides Redo that decides something for everybody. So it was asked the same way: every event's people were seated in
Rails, with tables of several sizes, before any of it was written here.

- **Try an action where nobody has used it.** Only 22 events have tables, but all 547 have people. Seating them all is what found the crash, the loop and the people left out.
- **Ask twice.** Saving an arrangement that nobody changed moved every table, a little each time. The old data shows it: one floor plan starts in the fourth row and column. An existing test
  had the shifted places in it as what's right. A test that was written from what the code does can't say that the code is wrong.
- **Who is number 0?** Leaving record 0 out would have been the obvious fix for seating Nobody. In 14 events it's a judge, a DJ or an emcee. The data was asked first.
- Seating is a package of its own that never sees the database: people, pairs and locked tables go in, tables come out. That's what let 6,000 random events be tried, for the
  rules that must always hold. It then agreed with Rails at the first comparison, all seats of all tables.
- The comparison found an 18th bug by accident, as an option in two events has the same name as the title for the main tables. The browser found the 19th: tables could only be swapped by dropping one on
  the other's edge. In both apps, and in no comparison, as the script is the same one. **What's carried over unchanged needs trying too.**

## Phase 5: output, and what was left (December 2026)

**Verdict: go on.** Everything that's printed, exported or played for one event comes from here, along with recordings and assigning judges. With this, an event can be put together, danced, judged and
printed without Rails. It's the same as showcase for every live event that can be compared (545), wherever the data has it. Not shown: any of it in use, an upload to the real cloud with a real key, and
recording on an iPad.

- **33 commits in showcase fixed something found on the way**, beside those that moved its PDFs to Typst. Most of the bugs were in what's seldom looked at: exports, ties in finals, recordings.
- **The best port was to change showcase first.** Its PDFs were web pages printed by Chrome. With templates that take data, both apps use the same ones, and what's compared is the data. It
  was less work than porting twenty pages, and showcase has the benefit whatever becomes of this app.
- **What a comparison can't see decided what was found.** Files, sound, microphones, memory, and pages that both apps draw the same: these took a browser, a stand-in for the cloud, or reading.
- Still sent to showcase: a person's, a studio's and solos' JSON, `/heats.csv` and `.xlsx`, sending invoices by email, and waking the print server.

**Invoices, heat sheets and heat books** agreed with Rails on 43 of 47 sample events at the first full comparison, 45 of 47 before invoices. The agenda and ballrooms had been written for other pages.

- **Write what the rule should be, not what the code does.** Prices were kept with each studio here, because that's where they belong. In showcase they were in a variable that the next studio overwrote,
  which reads well enough. The comparison then pointed at the one sample event where it mattered.
- All four problems were in both the web page and the PDF. The new templates had been checked against the web pages in every live event, and matched. **Two outputs of the same data agree about its mistakes.** It took a second program.
- Two of them were only in five or fewer events, and the sample had just one of those. For money, events with unusual prices were looked for with a query and compared first.
- The first test for the ballrooms passed without the fix. Each of the four was run with its fix taken out.

**Score sheets** agreed with Rails on all 47 sample events at the first comparison, and on every live one. Both of showcase's ranking bugs were still there to find.

- **Agreeing on all the data there is only says that much.** There are 240 live competitions with finals, and none has the ties that go wrong. With their marks replaced by random ones, few enough that couples tie, 6 of
  16 events differed.
- The ranking was written from the rules, with the Ruby beside it, and not line by line. A copy would have agreed, and been wrong too. One of the two was a doubt when reading the Ruby: a group inside a list that was
  taken for one of its members. Here the type of the list doesn't allow it.
- The other was invisible in the Ruby. A place is a whole number there or a fraction, depending on the marks, and the two aren't the same key. Here a place has one type.

**The six small lists** took less than score sheets alone, and agreed at the first comparison, as tables, the agenda and solos were there already.

- The DJ's list was the shortest page and had the most wrong with it. It asked the database for one heat of each number without saying which. **A short page that nobody complains about hasn't been checked.**
- The checker against the old page looked for what was missing in the new one. It also counted where there was more, and that's what showed how often the old page left something out.

**Certificates** were the only output with an upload, and with no Typst page to compare to a web page. Rails and Moon River agreed at once. What needed finding was in showcase.

- It was tried with what people really have: a photo, a scan, a rotated page, a front and a back, names with accents. Five things were wrong, and one of them, images, can't ever have worked where it's
  deployed. **What a feature needs installed should be a test, or be part of the app.**
- The preview and the PDF are two programs that must agree on where a name goes. The browser test measures the letters in both. Run with the old script, it failed on what had been suspected from reading it.
- An uploaded file isn't trusted to be what it says. Typst reads it by its contents, in a directory of its own, and what it can't read is the user's to fix: a message, not an error page.

**Heat sheets in parts.** The largest event's took Typst 2 GB, all that the print server has.

- Twelve variations of the template, a minute's work, showed that nothing in it was to blame: a table of empty cells takes more than half as much. Without that, the time would have gone into the template.
- The site says how many parts it's worth, and only the print server acts on it. This server still makes it whole, so on a small machine it needs the print server in front.
- The usual tools for joining PDFs keep every page and drop all the bookmarks. **Comparing the pages wouldn't have shown it.** It was found by asking what else is in the file.

**Exports.** Nothing in showcase tested these, and six bugs were there. The port was compared after they were fixed.

- Asking for every export of every event found the one that fails. The other five give a good answer that's wrong, and were found by counting: scores in the
  database against scores in the file. **A file that opens isn't a file that's right.**
- MoonBit's `sort_by` doesn't keep ties in their order. Ruby's doesn't promise to, either. An order that matters has to end in an id.
- A spreadsheet is a ZIP of XML and doesn't have to be compressed, so a writer took 300 lines and no package. Reading 1,092 of them back with the library that showcase uses was the test.
- The comparison ran the exported SQL and dumped what it made. That found carriage returns that `sqlite3` drops when it reads a file. The text itself looked the same.

**The Publish page.** Nine reports have a web page that nothing links to. They were how a PDF was made. Asking who links to a page, before porting it, saved about 1,500 lines of templates.

- Following every link on the finished page found one more to port, that the QR code goes to. The page itself had matched Rails for every event: **a page can be the same and still lead nowhere.**

**Songs.** They're the only thing that isn't in the event's database: 3,561 files in the cloud, for 87 events.

- Signing an address took 200 lines, most of it SHA-256. It was tested with the example that Amazon publishes and with what Ruby's own signer makes of made-up keys, so **no real key was needed to be
  sure of it.** A browser test then used a stand-in that works out each signature for itself.
- Keeping an address in the page looks simpler than asking for one when it's needed, and is why showcase's stop working after an hour. A redirect took two lines.
- showcase's playlist takes a job, a file, a channel to say how it's going, a button to clean up, and a rule to delete what wasn't. Sending the ZIP as it's made takes none of them. Its length is
  known in advance, so the browser shows how it's going. **Most of that was there to work around waiting.**
- What was hard to foresee was names: the unzip that comes with macOS changes accents in a ZIP that doesn't say it's from Unix. Only opening it with three programs found that.
- Five bugs were in showcase's songs. The upload never said that it worked: a quote in the wrong place had made half of the line a comment. Songs could be put in order, but were played in the order they
  were sent. In 12 events with songs, nobody had moved one, which might be why.
- A 280 MB upload took 1.2 GB of memory, which no comparison would show. **Try the largest there could be, and look at more than the answer.**

**Assigning judges** decides something for everybody, like Redo and seating, so it began with questions: who may never judge whom, what must be left alone, and what if nobody is there?

- 11 tests were written for those rules before showcase was changed, and 9 failed. One of the bugs loses work: assigning judges again deleted all that they'd given in categories that are scored
  as a whole. On a copy of the one event that has them, that was 220 marks.
- It was rewritten rather than patched, in showcase too: one rule, whoever has the fewest and may, in place of three ways to do it. The button for everybody and what's done for late couples had been two
  programs, with different faults. **Two ways to do one thing are two places to be wrong.**
- The port agreed at the first comparison, so rules were taken out of it to see that fail. Each was noticed, but the last in only one of 47 events. **When a check passes at once, find out what it can see.**
- Four areas compared in one run differed, and none did alone: each changes the event for the next. That was a fault of the run.

**Recordings** had been made four times in all the years, in three events. That was the clue, not a reason to leave them out.

- **A feature nobody uses may be one that doesn't work.** The arrow to the next heat kept the couples of the heat before, so a judge's second recording replaced their first. The link for students never
  opened. A recording that couldn't be sent was thrown away without a word.
- None of that shows on a page. The first came from trying it in a browser with a made-up microphone, and took a minute to see. The page's script is shared, so a port would have had it too.
- Here the comparison agreed on 47 events while **every upload failed**: it can't send what Rails would have to keep. The browser test found it at once.
- A student's link is signed with showcase's secret, under a name of its own, so neither app can read the other's. Links already given out stop working at the switch, and which of the two secrets production
  sets is still to be looked up.
- Naming the dances of a final went into code that scoring uses too, and the full run found two pages of scoring that changed. It was meant for recordings only. **Run everything, not just
  what was worked on.** The fix then seemed not to work in the browser: its script is a build of its own, and was still the old one.

## A first proof (December 2026)

The rules for placing couples in one dance are now proved with `moon prove`, and the app uses that code. It took about fifteen tries, nearly all of them about the tool.

- **Saying it so it could be proved made it simpler.** Showcase follows the rulebook's procedure, with runoffs within runoffs. What it comes to is one question: which of two couples does better at the
  first place that tells them apart? The rest follows from that, and it's shorter.
- 44 claims, 10 seconds. Five mistakes put in on purpose were each refused, at the right spot, and so was a false claim.
- The old code stays, in a test, as a second opinion: they agree on 20,000 made-up dances. Printed scores still match showcase in all 21 live events with finals.
- **Recursive definitions don't work yet:** the prover isn't told what they say, and nothing warns of it. Counting and adding up from Why3's library do, and so does "there is a first place where...".
- `→`, `!`, `&&` and `||` only work inside predicates. Names such as `to` and `end` are Why3's own, and give a syntax error in a file you didn't write. Solvers need a time limit from outside.
- **A comparison that compared nothing looks much like one that passed.** The first one skipped every event as "old schema", and the area chosen first doesn't show places at all.
- Worth it for small rules that matter and can be said in a sentence. Not for pages, forms or anything with a database.

**CI (December 2026).** The checks all leaned on real events, which can never leave this machine. An invented event and the data of showcase's own tests turned out to do for nearly all of them: every area agrees on both,
in three minutes. The differences they found first were in what was made up, not in either app. Real events are still what finds the odd cases, so those stay for before anything goes live.

## Many events from one program: a trial (December 2026)

One program served all 547 events in the index, each from a copy made when it was first asked for (`EVENTS_FROM`, in `server/events.mbt`). Nothing in `app/` had to change.

- 5,470 pages, asked for 24 at a time in no order, with only 20 databases kept open: every one was what a program with only that event gives.
- On a Mac, from a folder and one at a time: a first visit took 1.0 ms (median) and a later one 0.3. With all 547 open it used 128 MB. How long it takes from the cloud isn't measured yet.
- **What ends the program ends every event.** Printing two log lines at the same moment did, as the async library aborts when two tasks write to one stream. `println` doesn't, but keeps what goes to a pipe, so a log says nothing for a while.
- Four mistakes were put in on purpose: another event's database, another's owner, two copies at once, and closing one that's in use. The first test missed the last, since every request was over too soon. It took
  a form sent in two halves.
- Not shown: many people at once, live updates, or moving an event. What's saved is in the copy only.

## Summary, Settings and Clone (December 2026)

- **Saving a form as it is found what comparing with Rails couldn't.** Both apps removed heats when the list of dances was saved untouched, for dances with a comma or two spaces in their names (three of 47 events in the
  sample). Showcase does it too, so comparing the two says nothing.
- Going by line number, as Rails does for ages and levels, is right until a line is added. Then everyone's level is wrong, and nothing says so.
- Every live event was needed: the only one with gaps in how its levels are numbered isn't in the sample, nor are the two where Rails refuses partnerless entries.
- Some comparisons failed only because macOS had no address left for a connection (`EADDRNOTAVAIL`), though few were open. `bin/compare` now waits and tries again.
- **An explanation that fits isn't the cause until it's traced.** A test of recordings failed at the same time, and was put down to that too. Then it failed on Linux. It waited for what was so already, so it hardly checked
  that recording again replaces the first, and sometimes looked at the wrong moment. Wait for something that only the step itself makes true.

## Scores while judging goes on (December 2026)

- What Rails leaves to chance (which of those who tie comes first) made half of the differences at first. The comparison now puts both in the same order, and where Rails shows one of several, checks that it's one of ours.
- **Rare events found the faults in showcase, once more.** Professionals who dance something twice, a competition whose first couple is scratched, and a final with a place missing are in a handful of live events each.
- A made-up event with few enough scores to add up by hand showed what comparing had passed over: shares of 200%, which both apps gave.

## Calculations, and feedback buttons (December 2026)

- The rulebook's procedure had been kept as a test's second opinion on the proved places. It now tells the page why, and the same test has the two agree on 20,000 made-up dances. What explains an answer needs checking against it.
- Where parts of a competition share a heat, Rails' account is of all of them. Giving each part a heat of its own, in both copies, left the rest of every page to compare, rather than marking it as different.
- **Try a form from where an event starts.** The worst fault in the editor, names lost by changing an abbreviation, only happens before an event has buttons of its own. Every event with some would have hidden it.

## The documentation (December 2026)

- Rails makes the pages, so there was nothing to port but what's around them. Following every link, in them and to them, found what comparing pages can't: addresses that end in `.md`, and links from the app that only worked from some places.
- An error from SQLite was logged by its type alone. The log now has what it said.

## Live updates without Navigator (December 2026)

- What they're for is less than what they can do: the heat that's on, and that scores changed. Keeping only the latest of each made slow pages, reconnecting and many events simple.
- Showcase's script gives up after one try. That was read in the code first, then seen: the new test, run with showcase's scripts, leaves the counter on the old heat.
- **A limit that's never been reached is untested.** With more connections than files it may open, the server ended, and every event with it, from the library's own loop. It had nothing to do with WebSockets, but they'd have found it on the day. It now waits.
- 600 connections at one instant were refused now and then. A plain server in another language did the same: this Mac lets 128 wait. The pages try again, each after a time of its own.
- In that test, with everything on one Mac, a heat reached all 150 pages of its event within 11 ms while scores were being saved, and the server used about 21 MB. Phones on a real network weren't tried, nor was a proxy in front.

## Listening to more than this machine (December 2026)

- Whoever's on this machine may see everything, as in showcase. Going by the proxy's header alone was enough only because nothing else could connect. **What's safe because of where it runs has to be looked at again when that changes.**
- The library's `client_addr` gives the server's own address. The test that someone outside is refused passed with it, since then everyone was refused. The one that someone here is let in didn't. Test both.

## A log (December 2026)

- Of 17,612 lines that showcase logged in 55 minutes, 78% were queries, and 817 were requests, which is where one looks. The rest repeated those, or were a Rails starting.
- Testing what a log leaves out takes a list of made-up secrets, sent every way there is, and a search of all of it.
- Showcase's script reports its own failures to report: 1,656 times in under a second, without a network. That was known, and worked around in the judges' pages only. **A cause that's found in one place should be looked for in the others.**

## Checking the Durable Object (December 2026)

- What isn't built by the regular checks stops building: the prototype had, a day after it was last compared, as the app had two more fields. It's in `bin/ci` now.
- Of the areas chosen for it, none noticed when failed saves weren't undone. One of the others, `multis`, did. **When only some checks are run, choose them by breaking something and seeing which notice.**

## An image (December 2026)

- It's 63 MB compressed, most of it Debian and Typst. Showcase's is 369 MB.
- **Breaking the image on purpose explained something the documentation had wrong.** Without OpenSSL, live updates failed too, not only the cloud: the async library has it make the WebSocket's handshake, and loads it as it runs, so `ldd` doesn't list it.
- A check that the files for HTTPS were there passed. One that asked for something over HTTPS showed that a wrong bucket was reported as `Missing.Missing`.

## Two browser tests that failed on GitHub only (December 2026)

- Running them slowed down (`taskpolicy -b` on a Mac) brought one back at once, with the same numbers. It counted what the browser had been told of, which comes late, and not what the network refused.
- The other, stopping work without a network, didn't come back in 9 slowed runs. **Reading the page's script gave a cause that could be tried on purpose:** its line of status was written again with each report from the worker, so a link being clicked was replaced under the pointer, and the click lost. That was so for judges too. It fits what GitHub showed, but wasn't seen to be it, so the test now says where the page was.
- Two guesses before that were wrong, and trying each showed it.
- It failed again a day later, and by then the test said what the page did: "Not stopped: 0 changes still to be sent". **A message that can't be true was the best clue so far.** A page that loads in full asked to stop twice, and the second time found the storage gone and took that for a failure. Asking twice on purpose brings it back every time.
  The lost click was a real fault too, but not this one.

## The first deploy (December 2026)

- Nobody could sign in. One user in the index had something else where the name and hashed password go, and Apache's `htpasswd`, which checks passwords, then refuses everyone who gives the right one. Showcase's library
  passes over such a line. **The tests' password files were all well made. The real one was only ever used by Navigator,** as trials here were run with `--no-login`.
- A wrong password got the right answer all along, so refusing people proved nothing. Checking a sign-in from outside takes one that works.
- The public heat list asked for a password. The check of who may see what had asked for that page, but always as someone. It now asks for every page as nobody too.
- The log said that the password was wrong. It's now an error of its own if `htpasswd` fails for any other reason.
- **Adding a demo led to a hole in showcase.** Asking which pages it left open, one after another, came to a password form that took no token for the first user without one. It had been read many times for porting, but not asked who could use it.

## Getting an event to Cloudflare and back (December 2026)

- **Loading an event reads it back and compares every value, and that found something at once.** Cloudflare takes every number as a floating one. Columns with a type make whole numbers of them again, but those of `sqlite_sequence` have none, and had 32.0 for 32. Comparing with Rails never looked at that table.
- Rails' answers about who may see what, 11,025 of them, could be asked of the Worker as well, with real passwords. All agree but for downloading the database, which it says it can't do.
- Nine faults were put in on purpose. The checks found eight. The ninth let a page ask for another event's updates, which it doesn't get anyway, as each event has its own object.
- An object that's asleep can't send the ping that told pages they were connected, so now they ask, and the runtime answers for it.
- Building the indexes is most of what loading an event costs: the largest one's 22,370 rows count as 97,686 written.

## Sending events home (December 2026)

Tried only with events, a cloud and a webhook that are made up, except that showcase's own script fetched an event from there, and had the same values and time.

- **Being in the cloud isn't being home.** The webhook copies on only the databases that an inventory lists, so one that was only put there would never have reached the admin's machine, and nothing would have said so. Reading the scripts at both ends showed it.
- **Changes, faults and ends in no order found what the planned cases hadn't**: a server that was told to stop in the middle of sending took the change for sent, and only a later change would have sent it. It showed in a few of a hundred runs. Being cancelled doesn't pass through the code for a failure.
  Now only an answer that it's stored counts. There's a test that stops it at that moment, every time.
- After an answer that never came, the time that was stored was unknown here, and could be used again for a later copy. The admin's machine would then have kept the older one.
- 6 faults put in on purpose on the server and 8 on Cloudflare were each found. One on the server wasn't at first, a change that's still coming in while an earlier one is sent, and has a test now.
- Cloudflare gives no file of an object's database, so SQLite's own build makes one there, and every value is compared before it's sent. The JavaScript that comes with that build makes code as it starts, which isn't allowed there, so `object/sqlite.mjs` calls it directly.
- What MoonBit exports to JavaScript comes out as something else than text if it can raise.
- The runtime for Cloudflare on this machine forgets alarms when it ends, and setting one for the same time again does nothing. Cloudflare says that it keeps them, but gives up after six failures, so an object that wakes sets its own again.
- Not tried yet: whether the real cloud refuses a copy that isn't for the version it has, everywhere and at once. All of this rests on that.

## A real day again, from a log (December 2026)

One day of a real event was sent again to both apps, from the copy of that morning: 3,386 requests, 3,087 of them scores. (`bin/from-log`)

- **Every row of every table was the same in both, and every answer but one**, a redirect after removing a heat, where Rails goes nowhere.
- Against the event itself, as it was saved the next morning, 1,366 of the 1,371 scores that weren't changed after the log ends came back. **So a backup and a log give nearly everything back, and not everything.** Why not:
  - Lines are lost when there are many at once. Dealing judges wrote thousands in three seconds, and about a thousand came. Four comments that were sent among many other lines were lost or cut.
  - New rows were numbered one higher that day than they are here, so a comment went to a heat that isn't there. Nothing in the log says why. What's made again has to be given the number it had.
  - Judges are dealt by chance, so doing it again deals others.
- Making it again from the queries that Rails logs was tried first, and is worse: those are the lines that get lost. Requests write only a few each.
- Showcase's own script for this, `bin/replay`, sets the last feedback button that was pressed, where the app turns each on or off. It wasn't the script's fault that nobody knew: nothing compared what it made with what had been there.
- This app's log doesn't say what was sent, so none of this can be done for it yet.

## A model of moving an event (December 2026)

`models/moving.qnt`, in Quint, before any of the code. TLC looks at every order in which things can happen, up to a few changes, decisions, lost disks and messages on their way.

- **It found a hole in a design that had been talked through and looked right.** After a forced move the new host says that it's ready from one copy, loses its disk, and loads again from an older one, as a listing can be out of date. The first message then arrives, and it's told to go on. A saved change is missing, and nobody is told. So the answer names the copy, and the host only opens with that one.
- **Trying things at random said nothing was wrong, and meant little**: in 50,000 runs, not one planned move with something in it was completed. Ask what was seen to happen as well as what wasn't.
- Each safeguard was taken away in turn, and a rule was then broken each time. One first seemed not to be needed: the limits were too low for what it guards against.
- What's built already, where a copy replaces the last one if nobody else has changed that, isn't enough for moving. A host that was cut off can come back and send before the new one has, and then it's the new one that's refused.
- The model isn't the code. It leaves out showcase, the admin's machine being lost, and people finding their way to the right host.

## Storage of our own (December 2026)

Three S3 servers were tried on an empty machine, to have a trial that touches nothing else: Versity's gateway 1.12.0, RustFS 1.1.0 and SeaweedFS 4.60. All refused to put a copy in the place of another, also with eight writers at once, and none lost or cut short a copy that it had acknowledged when it was killed (three times each; the power wasn't cut).

- **Nothing that this app sent could have been stored, by any of them or most likely by Tigris.** S3 wants to be told a file's size first, and the HTTP library left that out: silently, even where it had been given. Events going home had passed every test, and songs too, as both stand-ins took whatever came. **A stand-in has to be as strict as what it stands for**, and what it's strict about has to come from the real thing. Both now refuse as S3 does.
- Versity's was chosen for the trial: each copy is an ordinary file, and it used the least memory. RustFS didn't give back what had been noted with a file, when it was asked in the way this app does; why wasn't looked into.

## Copies, and health (December 2026)

Copies that are new files took the place of one that was replaced if nobody else had changed it. There was less to go wrong, and the code for it could go: no choice between two versions, no inventory, nobody to tell.

- **An answer that never comes costs one more copy, and nothing else.** The host finds that the name is taken, sees that it was itself, and uses the next number.
- 23 faults were put in, one at a time. Three weren't caught at first, and have tests now: on Cloudflare, a change that comes while an earlier one is being sent, and news that reaches the list late; on a server, an event that isn't noted as changed before it is.
- Most of the server's seemed not to be caught either, as the tests had run the program from before. **A fault that nothing catches has two explanations. Look first at whether it was there.**
- The list on Cloudflare says what events told it, and a list can be wrong. So it's never what decides whether something is sent, and what it can't be told now, the event tells it when it next tries.
- Two comparisons failed on GitHub, with questions that got no answer. `bin/compare` finds a port that's free, lets it go, and starts the server there, and something else can take it in between. Doing that on purpose failed in the same way. It now waits for the server to say that it's there, and takes another port if it can't be.
- On the trial's machine, with copies of 274 real events that were all changed at once, all were in its storage 11 seconds later, sent one after another. Told to stop with all of them waiting, it took 11 seconds too, of the 25 there are.
  A new disk then had the last change of every one. The storage was on the same machine: further away it takes longer, and a stop with that many waiting might not be long enough.

## Moving events (December 2026)

What the model says is written once, in `moving/`, and the admin's machine and the hosts both ask it what's next. It does nothing itself, so 20,000 runs of 150 steps, with an admin and three hosts and everything that can go wrong, take two seconds.

- **Those runs never found the hole that the model had found**, not even once a listing could be out of date in them too. It needs too many things in a row. The model looks at every order, and chance doesn't, so that case has a test of its own now, step by step.
- They did fail once with nothing wrong in the rules: in the test, a program that had been restarted still got the answer to what it had asked before. A test's world has to be right too.
- Between real programs, two things were wrong that the rules can't see. An event that nobody had asked for was never closed, as its host had nothing to close, so it couldn't be moved. And a form that was still arriving when its event was to be moved got an error, though the move waited for it.
- 19 faults were put in, one at a time. Four weren't caught at first: that hole, writing over what a host still had from an earlier turn, an old answer that comes after a newer one, and changes that were left on a host when its event was taken by force. Each has a test now.
- **A fault can also seem to be caught.** Some runs failed because a port was in use, and counted as if they'd found it. Read why a test failed, not only that it did.
- All 91 checks passed, and then the image couldn't be built: `moving/` wasn't among the folders that are let into it. `bin/ci alone` looks for that now.

On the trial's machine, with copies of 274 real events and a bucket of their own. After every step each event had the last change that had been taken, was otherwise the same in every row, and was sound.

- One event, the largest (2.8 MB), changed and moved 20 times: 218 ms in the middle, 257 at most, until the new host took a change.
- **To empty a host, move its events one after another.** That took 26 seconds for all 274, and an event that was in use took no changes for 123 ms at most. Asked for all at once it took 18, and one took none for 13 seconds, as each is closed until its turn comes.
- Hosts were killed in the middle, the one that events went to and the one they came from, and so was the admin's machine. Started again a second later, they finished.
- A host was killed with changes to 10 events that it hadn't sent, and its events were taken by force. When it came back all 10 were told of, with what had been missing in them.
- **The storage found what the stand-in couldn't.** If a name is taken it says so at once, and hangs up while a larger file is still being sent. The host saw only a broken connection, and tried the same name for ever, so an event whose host was killed at that moment was stuck. The stand-in read everything first. Now it hangs up as well, and the host looks whether the name's there.
- Hosts dealt with one event at a time, so one that had to wait held up the others. It's eight now.
- What takes the time there is the disk: 4.3 ms to be sure of one write, and storage, hosts and the admin's machine share it. With the programs' folders in memory all 274 took 4.6 seconds and not 21.
- The first three tries at "killed in the middle" killed it when nearly all was done. It said so only because it printed how many were left.

## The log, kept (December 2026)

- **An event was made again exactly from its last copy and the log.** On the trial's machine, with a copy of a real event, 3,000 scores were sent in 20 seconds and all were in the log. Its host was then killed and its disk taken away, with 500 more scores that no copy had. `bin/rebuild` asked for them again, and no row differed from what had been on that disk, but for the times.
- **How much that adds depends on when the log is sent.** There it was every 5 seconds, and copies every 5 minutes. If both are sent every 5 minutes, the log has little that the last copy hasn't when a disk is lost. It does if only the copy failed, or to see who did what.
- Showcase's log lost most of a few thousand lines that came at once. These go to the disk before anything else, and 3,000 requests from 40 clients at once were all there.
- What was sent had to have a place in order. Two requests in the same millisecond, or a copy that's made between two, can't be told apart by the time.
- Of 23 faults, 7 weren't caught at first. Four were on Cloudflare, where what went wrong in the stand-in always happened to the event's copy, which goes first, and never to the log. One seemed uncaught and was: the test ended because a line was cut in half, and never said FAIL.
- A line that says that lines can't be written is one more that can't be. It's told once, and only where it's printed.

## One address in front (December 2026)

- **A move needn't be noticed.** On the trial's machine, an event moved four times while 8 people asked for its pages through the front: 180 pages, none refused, the slowest 2.4 s and half of them within 0.7 s. In the test here it's four moves during 2,300 requests, forms among them, with the slowest 54 ms.
- What makes that simple is that a host says when it hasn't got an event, having done nothing. The front may then be wrong about where events are, for as long as it likes.
- The way through the front takes longer: 1.8 s against 1.2 s for a page of 550 KB, from America to a machine in Finland. Events should be near those who use them.
- The front's test said that all had passed while three lines said FAIL: it had a copy of the count from before it began. Of 12 faults, 4 weren't caught at first. One did no harm, and one showed something that wasn't needed.
- `kamal-proxy` takes no name of one letter for where to send things.

## Fly.io as a host (December 2026)

- **A disk that stays found two faults that no check had.** A host kept the first index it ever fetched, and the first list of passwords. New events never reached it, and someone whose password had been changed, or who had been taken off, could still sign in with the old one, however often it was started again. The trials until then had no disk, or started with an empty one. What's fetched "unless it's here already" has to be asked: and when it's old?
- They were found because the trial had an event that's made up, with a user of its own, added after the hosts were there.
- An event moved eight times between Virginia and Finland while 8 people looked at it and one changed it: 817 pages and 33 changes, none refused, and each change was there for the next to see. The slowest change took 2.6 s.
- Killed right after a change that no copy had, Fly.io's machine came back by itself with the change on its disk, and sent it. Someone who asked meanwhile waited 12 s for their page.
- A page of heats came in 0.16 s from Fly.io and in 1.35 s from Finland, asked for from America. The same event, through the same front.
- In an earlier run a form got a 503 that's in no host's log. It hasn't come again in 43 more, and isn't explained.
- A test's script that can't read an answer says nothing about what it's testing: twice here it had changed nothing, or couldn't tell.

## Cloudflare as a host (December 2026)

- **An event goes between a server in Finland, Fly.io and Cloudflare while it's used.** On the real ones, an event that's made up moved six times while 8 people looked at it and one changed it: 802 pages and 34 changes, none refused, each change there for the next to see. A move took 3 to 5 s, with the time to ask for it. The slowest page took 2.1 s and the slowest change 2.9 s.
- The rules are one piece of code for all of them (`moving/`). What differs is how each hears of news, and holds an event.
- From America, on a connection that's open: a change takes 0.1 s on Cloudflare and 0.04 s on Fly.io, and the front adds next to nothing. Measured with a new connection each time it had looked like 0.9 s and 0.4 s.
- Cloudflare asks for news once a minute, and the admin's machine took a host that had been quiet for a minute to be away. It would have refused some moves, now and then. No test is quiet for that long.
- What's to run each minute there began 8 minutes after it was first deployed.
- **Twenty faults were all "caught", and none was**: in a copy of the project the test failed for a reason of its own. A run with no fault has to be among them. With that, 14 of 20 were caught; two of the rest needed tests, and four do no harm or can't be seen here.

## The admin's machine for studios' owners (January 2027)

- Hosts hear of a new password the way they hear of moves, so it counts within seconds and nothing restarts. Showcase tells people to expect a minute.
- **What's random isn't always a secret.** The program's random numbers start from the clock, which is right for shuffling couples. A link made from them could have been guessed. Links come from the system's own.
- **A link in an email has the address that the request says it came to, and anyone can say anything.** So the admin's machine only takes these requests from the front, which has a key and knows its own address.
- Of 20 faults 19 were caught. The other was that Cloudflare wasn't told at once: it asked anyway, for a reason left over from a move just before. A test of being told has to wait until nothing else would have it ask.
- **Near is not enough.** The list of studios took up to 1.7 s, from America by way of Finland. Kept by the front, it still took 0.8 s for most: each copy of the front that had just started asked Finland where the events are before it sent what it had. Now it goes on with what was kept and asks meanwhile, and it takes 0.07 to 0.36 s.
- An event that's made is on its page 30 ms after it's asked for, with all of it on one machine. Most of the work was for whoever hasn't heard of it yet: another copy of the front, or its host. Each of them said that there's no such thing, or sent people to a host's own address.
- **A fault that was there, and did nothing until now.** The admin's machine said which index is the newest after it had put back what wasn't sent yet. Hosts would have taken an older one for that, and not looked again. Passwords aren't in what it's told by, so it only mattered once access could be changed. It was found by reading, and the test that was then written for it does fail without the change.
- Of 8 faults in handing emails to a mail server, 7 were caught at first. The other was there, and the check looked before the second try had got that far. And a sender's name with an accent went out as it was, which a test of the lines found.
- Of 24 faults in who has access, 21 were caught at first. One was in a line that did nothing, and it's gone. Two needed the index to be out of reach at the right moment.
- Of 20 faults in making events, 14 were caught, and two more only seemed to be, as the test didn't start. Four needed the made-up cloud to be slow or to refuse at the right moment.
- A test that needs the Cloudflare build ran, in CI, beside the step that makes it. It passed, as it happened to come late enough. Here it always would have: what's left from the last build is there.
- Showcase's page lists every user id for anyone. Some accounts there share an address, which a page that asks for one has to expect.
- **A test that fails now and then in CI had found two faults.** Someone says that they've looked at a late copy, just while the admin's machine is looking for some: it was reported again. And a host that couldn't ask the admin's machine, and then found that it had forgotten decisions, never said so: it only spoke at the third failure in a row, which was used up. Both are likeliest when a machine is slow or was restarted, and both have a test that brings them about every time.
- The other failures were the test's: it took for granted that a host knows what the admin's machine has decided at that moment. Running it slowed down (`taskpolicy -b`), two at a time, showed five such places within minutes. Here at full speed it had always passed.
- **Moved to a machine at home, the admin's program said that it was well and couldn't save anything.** The trial's storage has an IPv6 address only. The machine could reach it, which had been tried, and a container there couldn't, which hadn't. Moves and links worked, as they don't need the storage; a new event and a change of access waited on its disk, and went through once it could be reached. `admin/start check` now asks from a container, and `admin/hand-over` does that before it stops anything. `/health` still doesn't say that changes are waiting.
- The first start on a new machine failed: Docker was asked for a container by a name that the image has too. It had only been tried up to the point of starting.
- **Given an address in the same zone as the servers, the front asked them over HTTP.** To names in its own zone, Cloudflare speaks as that zone's encryption setting says, whatever the address in the code begins with. At workers.dev it hadn't. The servers sent every request on to HTTPS, so what showed was a wrong redirect; people's passwords would have gone along in the clear. A flag in `front/wrangler.jsonc` has it ask as anyone on the internet would. Nothing that runs here could have shown it: a new address needs to be tried where it is.

## Real storage (January 2027)

- **"Only if there's none yet" did nothing between two places.** In a Tigris bucket of the usual kind (Global), a program in Helsinki and one in the US added a file by the same name at once, 40 times. Both were told that they had, each time, and one file was lost. A list was 0.3 to 0.4 s behind, 2 s at most, and a file that was replaced 3 to 4 s. A new file, asked for by its name, was there at once, 60 times of 60, and that's what a planned move needs. Nothing of this could show on one machine, or in the trial's own storage.
- With `X-Tigris-Consistent: true` on each request, when writing as well, all of it was right: 24 races, 10 replacements, 18 lists. Left out when writing, 3 of 22 files were missing from a list. The documentation that was read doesn't have this header, and says to use another kind of bucket, so it's to be asked about.
- **Looking for that found a fault here.** A host that's told of a new index fetched it, and took it for the new one without looking. Given the one from before, it would have gone without a new password or event until the index changed again. It now compares, and asks again.
- A bucket's fork was made in 0.6 s, had what was there before snapshots were switched on, and neither changed the other. But removing a version for good in the original takes it from the fork too. So nothing that cleans up may run there while a fork is in use.
