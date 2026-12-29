# Moon River

A port of [showcase](https://github.com/rubys/showcase), a Rails app that runs ballroom competitions,
to [MoonBit](https://www.moonbitlang.com/). One set of code is compiled to a native server, one per
event, and to JavaScript, so that a judge's iPad can go on scoring without a network.

It is meant to replace showcase, an area at a time, behind the same Navigator and on the same SQLite
databases. If it can't, what was learned is in [LESSONS.md](LESSONS.md).

## What's here

| Area | State |
|---|---|
| Studios: list, page, new, edit, pair, unpair, remove | ported, compared with Rails |
| People: the lists, a person's page, the form with its packages, options, tables and questions, removing or scratching, back numbers, and a judge's settings | ported, compared with Rails and tried in a browser |
| Entries, solos, formations, multi-dances, dances, and categories with the agenda | ported, compared with Rails and tried in a browser |
| Heats: making them (Redo), the agenda by heat, moving, renumbering, undoing, scratching, scheduling late ones, the form for a heat, and who's over the limits | ported, compared with Rails and tried in a browser. The lists to print, not yet |
| Prices: packages, options and their questions, the event's own prices, discounts by age, and who has what | ported, compared with Rails and tried in a browser. The settings' other tabs, not yet: Navigator should send those to Rails |
| Tables, the event's and each option's: seating everybody, arranging and renumbering, one table's form, moving people, the lists by table and by studio, the public list and its QR code | ported, compared with Rails and tried in a browser |
| Payments: what each person has paid | ported, compared with Rails and tried in a browser |
| Who may see what | ported for those routes, compared with Rails |
| Judging: the heat list, its settings and QR code | ported, compared with Rails |
| Judging: a heat in every style, ballrooms that rotate, and opening a final | ported, compared with Rails |
| Saving scores, comments, feedback and ranks | ported, compared with Rails and tried in a browser |
| Everything that Publish prints, as PDFs: back numbers, labels, heat sheets, heat books, invoices, score sheets, guest passes, table lists, staff, question answers and the DJ's list | ported: the same templates and data as showcase, compared with Rails. Their web pages were only for Chrome to print, so here those addresses go to the PDFs |
| Callbacks, the counter, the emcee's Start Heat, and live updates | ported, compared with Rails and tried in browsers through Navigator |
| Scoring without a network: the judging pages, answered by the judge's own browser | ported, compared with Rails and tried in Chromium, in Safari's engine, and by hand on a Mac and a real iPad |
| Certificates: a template that's uploaded, with each student's name on it | ported: the same template and data as showcase, compared with Rails and tried in a browser |
| What Publish exports: the event's and the judges' spreadsheets, comments, names and studios, and the database | ported, compared with Rails for every live event |
| The Publish page, its QR code, the heats that anyone may see, and what people answered to questions | ported, compared with Rails for every live event and tried in a browser |
| Judges: who's there, and sharing couples out among them | ported, compared with Rails for every live event |
| Judges' recordings, and the page where a student hears them | ported, compared with Rails for every live event and tried in a browser with a made-up microphone |
| The rest of people's pages: JSON | not yet: Navigator should send these to Rails |
| The rest of a studio's pages: solos, and JSON | not yet: Navigator should send these to Rails |

## Set up

Needs Ruby with showcase's gems, Node, Apache's `htpasswd` (macOS has it) and the `sqlite3` command.

1. MoonBit, in this folder and not your home directory: install the version in `.moon-version` with
   `HOME="$PWD/.toolchain/home"` set, so that `.toolchain/home/.moon/bin/moon` exists. `bin/moon` runs it.
   Then `bin/moon update`, for the list of packages. (`.moon-version` is moon's own; the one to ask the installer
   for is the compiler's, `1.0.0-rc3+59b6157b9`.)
2. `npm --prefix test install`, then `npx --prefix test playwright install chromium`.
   To try Safari's engine as well: `npx --prefix test playwright install webkit`.
3. showcase's stylesheets and scripts: `bin/assets DATABASE`, and again when they change there.

```sh
bin/build && bin/build-offline
RAILS_DB_VOLUME=~/git/showcase/db RAILS_APP_DB=2025-boston bin/moon-river --no-login
```

then open http://127.0.0.1:3000/studios. **That changes the event's real database**: copy it first to try things.

It runs on Linux (x86-64) as well, built there in the same way, and needs only the C library and `htpasswd`
(Ubuntu's `apache2-utils`). Without Ruby there, copy `app/views_gen.mbt`, `head.html` and `public/` to it, and
instead of `bin/build` run what that does after `bin/templates`.

The server reads the environment Navigator gives Rails: `RAILS_APP_DB`, `RAILS_DB_VOLUME`,
`RAILS_APP_OWNER`, `RAILS_APP_SCOPE`, `RAILS_RELATIVE_URL_ROOT`, `RAILS_LOCALE`, `RAILS_CABLE_PATH`,
`RAILS_STORAGE`, `RAILS_PROXY_HOST`, `BUCKET_NAME`, `AWS_*`, `TURBO_CABLE_BROADCAST_URL`, `SHOWCASE_LOGO`, `PAPERSIZE`, `PORT`, and `FLY_*`.
`TYPST` names the program that makes PDFs, if it isn't `typst` in the path. It listens on
127.0.0.1 only, and asks for a password unless it's given `--no-login`.

PDFs are made by [Typst](https://typst.app), 0.15 or later. A path ending in `.typst` answers with a template
and its data, for showcase's print server (`smooth-pdf`), which Navigator sends `.pdf` to. Without one in front,
this server runs Typst itself. There's no web page behind a PDF as there is in showcase, so the print
server can't fall back to Chrome. The templates in `typst/` are showcase's `app/typst`; `bin/compare print` fails if
they, the fonts or the pictures differ.

## Checking

For every push, GitHub runs `bin/ci alone` (formatting, unit and property tests, proofs) and `bin/ci showcase` (every area against showcase, who may see what, and the browser tests). Both run here too. They use
two events that `bin/invent` makes up, so no real event is needed, or ever sent. What they can't tell is how odd real events are: before anything goes live, run what follows on those.

`bin/test` runs all of these but the last, in about two minutes.

| Check | What it says |
|---|---|
| `bin/moon test` | the framework, prices as Rails reads them, and the offline sync's properties, natively and in JavaScript |
| `bin/compare studios -- $(bin/sample)` | pages, redirects, notices, live updates and every table, against Rails |
| `MOON_RIVER_HOST=rubix2 MOON_RIVER=bin/remote bin/compare ...` | the same, with this app on another machine, such as one with Linux |
| `bin/build-object`, then `MOON_RIVER=object/serve.mjs bin/compare ...` | the same, with this app as a Cloudflare Durable Object, in Cloudflare's runtime on this machine. A prototype: the judges' offline download says 11 for Rails' 11.0 |
| `bin/compare-access DATABASE` | who may see what, at each level of trust, against Rails |
| `node test/studios.mjs DATABASE` | the pages in Chromium with showcase's own scripts |
| `node test/people.mjs DATABASE` | adding, editing, finding and removing someone in Chromium, and a judge's settings |
| `node test/entries.mjs DATABASE` | entering a couple in Chromium, changing it, scratching and restoring it |
| `bin/unchanged entries -- $(bin/sample)` | that saving any entry's form as it's given changes nothing. Rails isn't asked: it's what a form should do |
| `node test/formations.mjs DATABASE` | formations in Chromium: adding and taking off dancers, and a studio's own |
| `node test/dances.mjs DATABASE` | dances in Chromium: the form, dragging them into order, and arranging them |
| `node test/categories.mjs DATABASE` | the agenda in Chromium: a category's form, dragging heats with it, splitting it, the settings, and locking |
| `node test/heats.mjs DATABASE` | the agenda's heats in Chromium: dragging heats and couples, typing a number, undo, scheduling late ones, cleaning up, the form for a heat, and limits |
| `node test/tables.mjs DATABASE` | tables in Chromium: seating everybody, dragging tables and people, renumbering, a locked table, an option's tables, and searching the public list |
| `node test/billables.mjs DATABASE` | prices in Chromium: packages, options and their questions, dragging, who has what, and discounts by age |
| `node test/payments.mjs DATABASE` | payments in Chromium: adding, changing and removing one |
| `node test/multis.mjs DATABASE` | multi-dances in Chromium: numbering the dances, and splitting a competition |
| `node test/songs.mjs DATABASE` | the DJ's list and a dance's songs in Chromium, with a stand-in for the cloud that checks signatures and loses connections |
| `node test/solos.mjs DATABASE` | solos in Chromium: a song sent, kept and played, dragging, and the order |
| `node test/judging.mjs DATABASE` | a judge scoring in Chromium, and what's saved |
| `node test/live.mjs DATABASE` | live updates, through the real Navigator (built from `~/git/navigator`, which needs Go) |
| `bin/compare --browser heat -- $(bin/sample)` | the same pages and scores from the JavaScript build, as a judge's browser answers and sends them, against Rails |
| `node test/offline.mjs DATABASE` | a judge's browser with the network gone, silent, losing answers, or asking for a password (`BROWSER=webkit` for Safari's engine) |
| `bin/compare studios -- $(bin/sample --all)` | the same against every live event: for the end of an area |

`bin/sample` picks the smallest live event with each feature that matters, an old schema, and two at
random by date. **Before porting an area, add its features there**, and what to ask in `bin/areas/`.
Everything works on copies. No event data is committed.

## Proofs

`bin/prove` checks, for any marks whatever, what `placing/` promises about who is ahead in a dance (rules 5 to 8 of the skating system). It takes about 10 seconds. The promises are in
`placing/placing.mbtp`, in terms that can be read beside the rulebook:

- A couple with a place or better from most judges is ahead of any without.
- Two couples can't each be ahead of the other, and the order has no circles.
- Couples who are level are ahead of, and behind, the same couples.
- A couple that no judge put behind another isn't placed behind it, so a better mark never hurts.
- The code does exactly what the rules say.

Not proved: turning that order into places, places overall (rules 9 to 11), and that numbers don't overflow, as proofs treat them as unlimited. Tests cover the first two. The proof also trusts MoonBit's
translation, Why3 and the two solvers.

It needs Why3 1.7.2, which has to be that version: `brew install opam z3`, `opam init --bare --no-setup`, `opam switch create moonprove ocaml-base-compiler.5.2.1`,
`opam install --switch=moonprove why3.1.7.2`. It also needs `cvc5` (1.5.0, from its GitHub releases) in `.toolchain/provers/`. Z3 5.5.0 can ignore its own time limit and hang, so `bin/prove` ends it after 12 seconds.

## Layout

- `web/`: the framework. Requests, forms, uploads, escaped HTML, cookies. Knows nothing of showcase.
- `db/`: SQLite as a trait, transactions, prices in cents.
- `rows/`: a type for each table, written by `bin/rows` from showcase's `db/schema.rb`, and how to find,
  insert and update them.
- `app/`: showcase itself. `routes.mbt` is every route, `access.mbt` who may use them, `views/` the
  templates (`bin/templates` compiles them), `lower.mbt` a table made by `bin/oracle`.
- `scoring/`: a judge's scores, and the sync between their browser and the server.
- `native/`, `server/`: SQLite's C library, HTTP, logins, files. `offline/`: SQLite's WebAssembly, the
  service worker, and the script that shows how it's going.
- `placing/`: who is ahead in a dance, proved (see Proofs).
- `seating/`: who sits where, given the people, the pairs of studios and the tables that are locked. It knows nothing of the database.
- `xlsx/`: spreadsheets, without a library: plain tables, uncompressed.
- `cloud/`: signed addresses for files in the cloud, and a ZIP that's written as it's sent.
- `props/`: the sync's properties, run natively and in JavaScript.

Templates are ERB with MoonBit inside. Text is escaped unless its type is `Html`, and a template can't
run a query: it only shows what it's given.

## Scoring without a network

A judge opens `/scores/ID/heats` once, on the device they'll use. Their browser downloads the tables judging
reads and the pages' own files, and from then on answers that judge's heat list, heats and scores itself, with
or without a network. It sends what they've done after each page and score, and every 15 seconds while there's
something to send. A line at the bottom of the page says whether everything has been sent. **Stop**, on the
heat list, puts it back as it was, unless something hasn't been sent.

- To try it on a real device, `bin/try DATABASE` serves a copy of an event with a password of its own, for an https
  proxy to stand in front of.
- The site must be `https` (or `localhost`): browsers allow this nowhere else.
- The download and the upload are showcase's (`/offline/ID/data` and `/changes`), so Rails can check both.
- Callbacks, starting a heat and everything else still need the network.
- A final opened without a network uses the callbacks this browser last had from the other judges.
- If a judge scores the same couple on two devices, the last to send is kept.

## Differences from showcase

Meant, and allowed for in the comparison:

- Redo that swaps a heat for availability and then swaps it back leaves it as it was. Rails says it was updated.
- After a save that fails, the edit page lists a pair that was added with it. Rails shows the list from before.
- Removing a studio sends one live update for all its scores, where Rails sends one for each. They all replace the same thing.
- The studio list can be drawn without Event Staff (studio 0). Rails answers 500.
- Forms are accepted by where they come from (`Sec-Fetch-Site`, or `Origin`), not by a token.
- A browser without import maps is found by asking it, not by its name and version.
- The "forbidden" and "not found" pages are plain text for now.

- Taking an option back from someone names them and returns to the option's list. Rails leaves out the name and goes
  to a page that isn't there.
- Scratching someone's heats scratches all of them. Rails says so too, but skips any whose entry is no longer valid, such as
  after their type was changed. The same goes for scratching an entry.
- The box for a judge who dances is answered with whom they avoid, not with everything about them: the page reads no more.
- A page to go back to after editing someone has to be on this site.
- Back numbers are given even if two people of one type have the same name but for spaces ("Doe, Jane" and "Doe,Jane", from
  before names were tidied). Rails then gives nobody a number, and doesn't say so. Two live events have this.
- The list of couples works when someone has no age or level. Rails answers 500. Two live events have this.
- A change to an entry that's refused isn't told to open pages, and the form shows its heats as they are. Rails puts the heats back,
  but by then has told the counter, and shows them as if they'd been changed.
- An event that allows entries without a partner, but has no Nobody, isn't given one by looking at a form.
- The form for a formation's entry, which has nobody in it, can be shown, and so can one from the side of a Nobody who's a student. Rails
  answers 500.
- A page to go back to after saving an entry has to be on this site.
- The form for a new entry without anyone named is answered 400.
- The form for a new solo without anyone named is answered 400, and a solo's own page has no button to remove it: in Rails that button never
  works, as it doesn't say whose page to go to.
- A solo that can't be saved shows its form again with what's wrong. Rails answers 422 with a page that doesn't say.
- A new solo is refused before anything is saved, and a song's type is the one the browser gave. Rails looks inside the file.
- **Max Gap** tries fewer changes on a list of over 230 solos, so that nobody waits. It's random, so its answers aren't compared with Rails:
  a browser test checks what has to be true of them.
- Solos can be dragged past one whose entry isn't valid (three live events have such old entries). Rails answers 422 and nothing moves.
- A studio's own formation goes back to the studio when it's saved or scratched, not to the page of Nobody. (Showcase does that too now.)
- An event without a Nobody is given one when a studio's formation is saved. Rails does it when the form is opened.
- A formation with someone who isn't there isn't saved at all. Rails answers 404 with half of it saved.
- The list of formations and a formation's own page aren't here. Nothing links to them, and Rails can't draw the page.
- Splitting a competition by a part that belongs to another one is answered 404. Rails changes the other one.
- The list of multi-dances, and a dance's or multi-dance's own page, aren't here. Nothing links to them.
- The form for a new heat, and a heat's own page, aren't here. Nothing links to them: heats are added in an entry's form.
- A page to go back to after saving a heat has to be on this site.
- Two students without an instructor (14 live events have some) are asked for one when their heat is saved. The form then has their partner as before. Rails adds a blank to that menu.
- Dances can be dragged past one whose name isn't valid. Rails says it was moved, and it isn't. No live event has one.
- When a category can't be saved, its parts are left alone too. Rails has made or removed them by then.
- A new category sent without any fields is answered 400.
- Locking works for an event or category that isn't valid for another reason, such as a counter with an old kind of file (one live event), or
  two categories with one name. Rails says that it did, and didn't.
- Prices can be saved for an event whose counter has an old kind of file (one live event). Rails refuses, for the file.
- A package is given to people who aren't valid for some other reason, such as a student without a level. Rails counts them, and doesn't.
- Only the prices and the settings on the agenda's page are saved here, of all the event's settings. A request with any other setting in it is answered 404, for Rails to answer.
- How many a table seats can be saved for an event whose counter has an old kind of file (one live event), as its prices can.
- An amount of $100,000 or more keeps its cents.
- A package's or option's own page isn't here, nor a payment's. Nothing links to them.
- An amount paid is kept in whole cents, which is all the form allows, and a date only as a browser sends it, 2025-03-07. Rails keeps fractions of a cent and guesses at others:
  02/03/2026 is March 2.
- A dance whose name has a space after it (one old event) can be put in a category. In Rails its boxes do nothing.
- Where the event's year was mistyped as 0002 (two live events), a category's form has a box for the day. Rails lists all 740,000 days since.
- Someone with as many closed as open heats of a dance has the closed ones first in its list. Rails has them in no set order.
- For a date without a year, nobody is offered a day to come or leave by. Rails offers that day of the coming year.

Not done yet, here or in showcase:

- When an entry's partner is changed, whether that's too many heats for the new one isn't checked.

Files and links, and what's not done yet:

- A student's link to their recordings is signed with `SECRET_KEY_BASE`, or else `RAILS_MASTER_KEY`, and lasts 30 days, as in showcase. Links that showcase made don't work here. With neither set, there's no link.
- Recordings are sent and played from this app's own addresses, as songs are. The pages to list and edit them all by hand aren't here, as nothing links to them.
- Files belonging to removed or replaced recordings and songs stay where they are. Rails removes them in a job.
- A song's address is this app's, which sends the browser to a signed address in the cloud (`cloud/`) when it's played. Rails signs them in the page, so
  a page that's been open for an hour can't play any that weren't loaded by then. The keys are those that Fly gives an app with a bucket: `BUCKET_NAME`,
  `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_ENDPOINT_URL_S3`. Without them only what's in `RAILS_STORAGE` plays.
- A song that's sent here goes to this machine's disk under Rails' names, and then, on Fly.io, to the cloud, as in showcase.
- The DJ's copy of the playlist is a ZIP that's sent as it's made, with each song as a file of its own, named by heat. In showcase a job makes one page with the
  songs inside it, half as large again, and the page is told when it's ready; that page has to be loaded whole before anything plays. The ZIP has to be
  extracted first. A song that can't be found is listed in `NOT INCLUDED.txt`.
- Solos as JSON aren't here, nor a page for a single song or for every dance's songs: nothing linked to those but each other. Saving a song goes back to its dance.
- Removing a dance's song leaves its file in the cloud. Rails deletes it, even when what it was removed from is a copy of the event.
- At most 150 MB can be sent at once, about 40 songs.
- A notice isn't seen if the next page is one that Rails draws.
- While another program is writing to the database, the server waits up to five seconds and answers no one else.
- An event's file is taken out of WAL mode when it's opened, as showcase does, so that the file is all there is to copy. If another program has it open in WAL mode, the server doesn't start.

## Problems found in showcase

The DJ's list, fixed in showcase's PDF (its web page is as it was):

- When a heat has several dances on the floor, only one of them was listed. 78 live events have such heats.
- Competitions listed semi-finals that aren't danced, as eight couples or fewer go straight to the final.
- A competition with a semi-final whose dances weren't chosen yet was left out.

Scores, fixed in showcase:

- Nobody's scores could be printed for one event, as some of a heat's feedback had a slot and some didn't.
- In a competition of several dances, couples weren't seen as tied if one of them shared a place in a dance: 11 and 11.0 were different sums. They were placed in no particular order.
- When only some of those who were tied couldn't be told apart, they were placed twice: five couples could be 1, 4, 7, 7 and 9. (Neither of these two changed a place in the 240 live competitions with finals.)

Invoices and heat sheets, fixed in showcase's web pages and PDFs:

- Printed all together, every studio's entries were priced as the last studio's are. Their totals were right. (19 live events have studios with their own prices.)
- A scratched formation was still billed to its studio.
- Heats in a later part of a category that has its own price were listed as costing nothing, though the total had them.
- With ballrooms that couples rotate through, the heat sheet could give another ballroom for a multi-dance than the heat book does. (12 live events have those.)

Tables, fixed in showcase (3bbbfb84 to 02eab40a):

- Seating everybody failed when a studio and those it's paired with need more than eight tables, and went on forever with tables for one or two people.
- Nobody, who stands in for a missing partner, was given a seat. In 14 live events that record is somebody real, and they still get theirs.
- Someone whose record has something else wrong with it wasn't given a seat, and nothing said so.
- Each Save on the page to arrange tables moved all of them a row down and a column across. Dropping a table on another's text, rather than its edge, didn't swap them.
- Renumbering changed the numbers of locked tables, and giving a table a number that's taken could swap it with a table for another meal. Resetting an option's tables took people from locked ones.
- A Mac and Linux seated the same people differently.
- Those who have an option but no table for it were only listed if they were students, guests or professionals, not judges or a DJ; and someone who has it twice was listed after being seated.
- A table without a number failed instead of saying so, and a refused table for an option offered the wrong studios and then went back to the main ones.
- The page with the QR code failed for events without a location (13 live events), and the list of tables failed when two studios share a table that has no place yet.
- An option called Main Event (two live events have one) hid the event's own tables from the list by studio.

Fixed in showcase, and the same here:

- A judge's heat list didn't turn whole-numbered heats gray once they were scored, and marked multi-dances
  unfinished that were finished.
- When solos had the same heat number, the heat page could name one solo's dancers and save the score to
  the other. Each now has its own names, comments and score.
- The heat page failed when several dances shared a heat and the first was in no category, and with student
  judge assignments for a heat in a later part of a category.
- With number scores, the `cards` style showed the scores already given as blank.
- An event date such as 1/11/25 was misread, so scores given before the event weren't shown as early.
- Clearing one part of a four-part solo score deleted the rest. Judges scoring whole categories couldn't open
  a final, or score one of two students dancing together in rotating ballrooms.
- The callbacks page listed only the last part of a split competition, and wrote heat 12 as 12.0.
- A picture behind the counter didn't show if its file name had a `)`, and a formation whose solo has no lead
  or follow started with "&".
- Changing an entry's level, age or partner deleted its solos. If it had nothing but solos, or no heats, the save also failed with a 404.
- Changing only the level or age unscheduled every heat: the couple's own heats counted as a clash with themselves.
- Saving an entry in a competition that's been split dropped it from the competition, even if nothing was changed. Nine of the ten
  events with splits did this; the tenth goes by the agenda.
- Saving the form unchanged could also change the instructor of two students, the level of two professionals, the age where ages
  aren't kept, and who pays.
- Tab or Space on a box in the entry form put the key's name in place of its tick, which was saved as no heats.
- In an event with only open heats, saving an entry scratched any closed ones from before that was chosen, even if nothing was changed, and added
  open ones that weren't scheduled. The same went for only closed. Two live events have such heats.

Formations, fixed in showcase (9dcbbd48 to 254799fe):

- Opening a formation from the page of a student in it who isn't one of the couple, or a studio's own from the agenda, put them in place of the leader or follower,
  and the form's script chose somebody else for the place they had. Saving that untouched changed 185 of the 429 live formations.
- Saving a studio's formation put instructors on the floor who are only given credit, or took them off. So did a professionals' formation, or one where only some dance.
- Saving a studio's formation moved it to the highest level. Dancers and dances no longer offered were replaced, and someone listed twice was replaced by somebody else.
- With ten dancers or more, they were kept in the order 1, 10, 11, 2.

Limits, fixed in showcase (fbd1812e to d9d8539b):

- Someone with as many open heats of a dance as closed had them in either order (six live events).
- It listed professionals, whom nothing limits unless a dance has a limit of its own: 617 of the 743 lines in the live events. It lists those with a limit now, and so does a dance's own page.
- It added up someone's heats as leader and as follower, while entering a heat went by whichever was more. They're added everywhere now.
- Changing an entry only counted the heats that were added. With a limit of 3, it could go from 3 to 4, and then to 5. Open and closed heats that are danced together were each let up to the limit.
- When heats added for a couple who have an entry were refused, the form that came back had nobody chosen as partner, so saving it gave their entry to the first in the menu. The other heats that
  had been asked for were saved, though the page said they weren't.
- The explanation of a dance's own limit had no number in it if other dances have no limit (two live events).

The form for a heat, fixed in showcase (6c8a9fd9 to 2f556133). Saving it untouched changed two thirds of the heats that were tried, in all live events:

- It took the heat off the schedule if the agenda was open, or if the form was opened from the student's page, and restored it if it was scratched.
- It changed the age where ages aren't asked for, the judge it was assigned to if they aren't there, a level that isn't offered, and which dance of the same name it was, and so its place on the agenda.
- A heat moved to a competition that's split went by the parts of the one it was in.
- A heat could be changed to a dance that someone already had as many of as is allowed, or refused as one too many when it wasn't.
- The categories that were offered with another dance weren't saved.
- A mistake in the form lost the way back to the agenda, and scratching a heat from a student's page went nowhere.
- Remove didn't ask first. Its question was there, with a setting that turned it off.

The agenda's settings, fixed in showcase (7ae5745b to 2a833fe9):

- Locking the agenda only took buttons away. A page from before that could still redo, renumber, undo and clean, and saving its settings could redo everything. Dragging a category was already refused.
- Settings that couldn't be saved led to an error page. They're saved here: all that could be wrong is the event's date or its counter's file, which aren't on that form.

Recordings, fixed in showcase (e36df9cf to c9f8e970):

- Going on to the next heat kept the first heat's couples in the menu, so what was recorded went to them, in place of what they had, and wasn't shown.
- A student's link always said that the student wasn't found.
- A recording that couldn't be sent was thrown away without saying so. Deleting a new one only took it off the page.
- The arrows went by category instead of number, skipped finals, or offered a round there isn't. A heat of several dances was named after one of them.

Assigning judges, fixed in showcase (cfd4d53a to d8cd4911). It's used by a third of the live events:

- Assigning again deleted what judges had given in categories scored as a whole (220 marks, tried on a copy of the one live event that has them).
- It failed when judges have ballrooms and only a category has several (one live event), and when a judge was also dancing. If every judge was, it never finished.
- With no judge there, the assignments were cleared anyway. Reset assignments left those for whole categories.
- Couples entered late could get a judge who was dancing with them, or one from the other ballroom.

Heats, fixed in showcase (bedeea1e to 94de1f25):

- A couple scheduled late, where judges are assigned couples, got no judge if others in the heat had one, so nobody was asked to score them. In other heats, the judge with the
  fewest was meant to be picked, and it was one at random.
- Heats whose entry wouldn't be accepted now stayed behind when renumbering, in with others (three live events), and scratching one said that it had and didn't.
- Moving a solo didn't change its order, so the next Redo put it back (152 live events).
- The Schedule button put solos in with other solos (in 63 of the live events tried), and people in with those they avoid.
- After renumbering, heats went by the name of another part of their category in heat sheets and scores (37 of the 85 live events with parts; two still do). When the last part had no heats
  left, none of the parts counted.
- Sections of a locked agenda that are continued, in no category, or a level's couldn't be changed (50, 68 and 5 live events have them).
- After a move, the page lost back numbers and ages, repeated multi-dances, and had more Clean and Undo buttons each time.
- Links to a heat or category, and the way back after editing or locking one, led to a page with no heats on it.
- Heat 2.5 was shown at heat 2's time, times went by the first dance of a heat that has a longer one too (two live events), and moving a whole heat didn't tell the counter.

Payments, fixed in showcase (954e70c1):

- An invoice for someone who also pays for others took all of the payments off on each person's page. One live invoice does: it said -$600.00 twice, and what's left is -$150.00.

Prices, fixed in showcase (cf482702 to 275a6e49):

- Invoices charged an age's price for heats for its solos and multi-dances too, and ignored the prices entered for those. Three past events have such
  heats, and their invoices would now come to 33, 20 and 100 more. No other live event's invoices changed.
- Setting the size of an option's tables, on the page of its tables, took the option out of every package. Sixteen live events have options that are in packages (45 of them); none of
  those has tables yet.
- The lists of who doesn't have a package or option left out everyone with no package at all: 2,661 people over the 162 packages this is so for, in 59 live events.
- A new package that couldn't be saved came back as the form for an option, and what it included wasn't checked any more.
- A discount by age that's only for solos was dropped, for a misspelled name.
- The names "Amateur Studio" and "Professional Studio" didn't choose their buttons.
- The page of who has a package failed when nobody could have it yet, always said that packages were changed when they were added, and moving a price failed without Turbo.

Categories and the agenda, fixed in showcase (61f4a095 to d3e753c2):

- Saving a category unchanged could take its heats out of it (325 heats in 27 categories of 12 live events) or into another (895 heats in two events).
- "Remove this category", on the page for a later part of one, removed whichever category has the part's number. All 114 parts in the live events would do it.
- Removing a category of routines removed its heats, though the page says that it won't: 5,171 heats in 18 live events are in such categories.
- A category's own dances lost their songs and their places in multi-dances when they were no longer needed, or saving failed.
- In an event with routines, saving a category could put a split competition back together, or fail trying (42 heats in one live event).
- The later part of a category of routines couldn't be saved.
- A day given by name ("Friday") was cleared by saving, if the event has dates (35 categories in three live events).
- The agenda was empty for events that keep every level apart (five live events).
- The agenda counted entries in multi-dances more than once, and left heats without a category out of the total.
- "Customize ballroom and heat size?" was checked when nothing was.
- Closed heats of professionals ignored the category chosen for them.

Dances, fixed in showcase (4df46aa0 to e0ef52f2):

- The price entered in a dance's form was dropped, without saying so. The form has offered one in 192 live events, and no dance but a multi-dance has ever had one.
- A dance that's also among the routines has a hidden copy, found by its name. Renaming the dance lost the copy (three live events have such copies), and removing it
  left the copy and its heats. Copies didn't get the dance's limit either.
- A solo in a category of routines linked to the form of the hidden copy (433 solos in 13 live events), where a new name or removing it was only for the copy.
- A dance that's the second of someone's solo couldn't be removed: the page failed. 194 live events have such solos.
- The totals under the list of dances counted heats in hidden copies twice (28 live events), and the page that arranges dances showed the copies too.
- Choosing a closed category could fill in the solo category of whichever dance came first.

Multi-dances and their splits, fixed in showcase (24c33b67 to e413dadf):

- Putting a split competition back together could delete its heats, with their scores. "All" for one couple type did it.
- Choosing where a part stops could leave couples in no part, or in two. Now the change is refused if it still would, and nothing is saved.
- An old entry with no level or age made splitting fail, a part's name left out some of what it's split by, and on a phone the menu lacked levels.
- Parts didn't get the multi-dance's price or numbered dances, and changing or removing the multi-dance left them as they were.
- Saving a multi-dance's form unchanged added hidden copies of its dances (121 live multi-dances), or gave it a category (8).
- A new multi-dance lost "Scrutineering?", and one that couldn't be saved lost the dances chosen.
- "Reset ages" made one entry of two that differ in who the instructor is. 188 live events have such entries.
  It also passed over people and entries that aren't valid for some other reason, and counted them as done.
- A studio owner who's trusted to change entries (levels 50 to 74) could split the event's competitions by sending the request.

Solos, fixed in showcase (922bd892 to f336d8c8):

- Saving a solo's form unchanged gave two students the first instructor in the list. It could also change a partner, the level, the age where ages
  aren't kept, or the dance, or fail. Of 7,006 solos in the live events, 1,049 were changed by it, and 19 couldn't be saved. Changing the level lost who's billed.
- In an event with routines, the same made a routine of an ordinary solo, and moved those of professionals, or in no category, to another.
- Dragging a solo, or sorting by level or gap, gave heat numbers to solos without one and put scratched ones back. Max Gap also moved solos across a break.
- A category chosen in a form that was opened from a heat did nothing, and the menu for it could go away after choosing another dance.
- Where Nobody is a student (two live events), opening a solo's form from a list showed Nobody in place of the student, and saving it made that so.
- A studio's list of solos showed the others in a formation above the table, and saving from it didn't come back.

Not changed:

- A studio's list of solos leaves out a formation whose first two are nobody, though its dancers are the studio's. The same here.
- Saving a solo that shares its place in the order with another puts it last. Sixty live solos do. The same here.
- Saving puts a few old solos right, here too: two students without an instructor are given the first (three solos), and one who can't lead is
  no longer the lead.
- A dance's page of who's in its heats counts scratched heats in its totals, but not for each person, and leaves out those in its hidden copies. The same here.
- In five live events, 36 heats are in a split competition but in none of its parts, by their level, age or who leads. Nothing says so, here either.
- Saving a category puts a few things right, here too: 9am becomes 09:00, a day that isn't one of the event's is cleared (six categories), and parts
  are made or removed to match its heats.
- Two categories with one name, which one live event has, can't be saved until one is renamed. The same here.
- Saving puts a few old multi-dances right, here too: hidden copies of a dance are taken out (15), and parts get the same semi-finals as the whole (4).
- Saving the form for someone whose package includes an option takes away their seat at that option's table, even if nothing was changed.
  The box is disabled, so the form doesn't send it, and that's read as none. The same here.
- Answers given while adding someone aren't saved, only those given while editing. A new instructor marked independent
  isn't either. The same here.
- Someone added who's to avoid another isn't avoided by them until one of the two is edited. The same here.
- On a person's page, categories scored as a whole have a row but never a mark. The same here.
- At trust 50 and up, studio owners can edit their people, but choosing a package fails for them: `post_package` and `get_questions`
  aren't permitted. No event trusts anyone that far today. The same here.
- The edit form offers a default professional and a default guest package, but `studio_params` permits neither, so choosing one does nothing.
- For a new studio, `cost_override` runs after the studio is built, so it clears nothing. The form's script hides this by disabling the fields.
- In three old events, studio names stored with a trailing space can't be found by name, so those studios can't be paired.
- `User.studios_owned` puts the signed-in name into its SQL as text.
- A solo without dancers shows `[]` for its names. Here it's blank.
- The callbacks page lists each couple's judges in no set order. Here it's the same for every couple.
- An event can't be saved while its counter picture is of a kind no longer accepted. Sydney's in 2023 is a
  Photoshop file, so starting a heat does nothing there. Here it works.
- Pages post their errors to be logged, and a post that fails is an error. Without a network that goes round for
  as long as the page is open. Here the judge's browser stops it.
- Taking back the last thing in a score isn't sent to open score pages, which go on showing it. The same here.
- What's exported: a student's comments were under the leader's studio (6,866 comments, in 121 live events). A comment on a whole category made
  the export of all comments fail (two events). Where a judge scores each dance of a heat, both spreadsheets had one score, and not the same one
  (8,730, in 66 events). Scores for a whole category weren't in the judges'. Categories had ages where they aren't tracked. And two judges with the
  same first name would have shared a column, which no live event has. All are fixed there.
- "Include times" on the Publish page did nothing: the public list of heats always had them. 37 live events with times had turned it off. Fixed there.
- A dance's songs: uploading them never said it had worked, and stopped at an error page if one was there already. Saving one with a title that was blank
  or taken failed. Moving one hid the artists. The emcee's page played them in the order they were sent, not the one they were put in. All are fixed there.
- `/heats.csv` and `/heats.xlsx` have failed since the agenda has had ballrooms. Nothing links to them, so they aren't here.
- `/event.sqlite3` is SQL that makes the database, not the database, though the Publish page calls it SQLite format. The same here.

## Different on purpose

- An invoice can't be sent by email. Nothing in showcase links to that page, and it prints the invoice with a Chrome that isn't signed in.
- The Publish page doesn't wake the print server.
- A spreadsheet has a bold heading that stays in sight. Its sheets' names lose what Excel doesn't allow.

- Showcase takes $5 off for juniors in one event of 2024, by its name. Here ages have prices, and that event's old invoices don't have the discount.
- If a couple who isn't in a final is dropped on one who is, Rails redraws the list as they were entered. Here
  it stays as they're ranked. No page asks for that.
- The heat list doesn't refuse browsers too old for showcase's offline scoring (Rails answers 426).
- `/scores/ID/heats` sets the browser up and goes to the usual pages. In showcase it's a second set of pages.
- Scores from a browser are told of as they change. The same mark given again isn't, and feedback taken back is.
