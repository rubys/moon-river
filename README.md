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
| Who may see what | ported for those routes, compared with Rails |
| Judging: the heat list, its settings and QR code | ported, compared with Rails |
| Judging: a heat in every style, ballrooms that rotate, and opening a final | ported, compared with Rails |
| Saving scores, comments, feedback and ranks | ported, compared with Rails and tried in a browser |
| Callbacks, the counter, the emcee's Start Heat, and live updates | ported, compared with Rails and tried in browsers through Navigator |
| Scoring without a network: the judging pages, answered by the judge's own browser | ported, compared with Rails and tried in Chromium, in Safari's engine, and by hand on a Mac and a real iPad |
| The rest of people's pages: heat sheets, scores, invoices, payments, labels, certificates, assigning judges, and JSON | not yet: Navigator should send these to Rails |
| The rest of a studio's pages: solos, invoices, heat sheets, scores, labels, and JSON | not yet: Navigator should send these to Rails |

## Set up

Needs Ruby with showcase's gems, Node, Apache's `htpasswd` (macOS has it) and the `sqlite3` command.

1. MoonBit, in this folder and not your home directory: install the version in `.moon-version` with
   `HOME="$PWD/.toolchain/home"` set, so that `.toolchain/home/.moon/bin/moon` exists. `bin/moon` runs it.
2. `npm --prefix test install`, then `npx --prefix test playwright install chromium`.
   To try Safari's engine as well: `npx --prefix test playwright install webkit`.
3. showcase's stylesheets and scripts: `bin/assets DATABASE`, and again when they change there.

```sh
bin/build && bin/build-offline
RAILS_DB_VOLUME=~/git/showcase/db RAILS_APP_DB=2025-boston bin/moon-river --no-login
```

then open http://127.0.0.1:3000/studios. **That changes the event's real database**: copy it first to try things.

The server reads the environment Navigator gives Rails: `RAILS_APP_DB`, `RAILS_DB_VOLUME`,
`RAILS_APP_OWNER`, `RAILS_APP_SCOPE`, `RAILS_RELATIVE_URL_ROOT`, `RAILS_LOCALE`, `RAILS_CABLE_PATH`,
`RAILS_STORAGE`, `TURBO_CABLE_BROADCAST_URL`, `SHOWCASE_LOGO`, `PAPERSIZE`, `PORT`, and `FLY_*`. It listens on
127.0.0.1 only, and asks for a password unless it's given `--no-login`.

## Checking

`bin/test` runs all of these but the last, in about two minutes.

| Check | What it says |
|---|---|
| `bin/moon test` | the framework, prices as Rails reads them, and the offline sync's properties, natively and in JavaScript |
| `bin/compare studios -- $(bin/sample)` | pages, redirects, notices, live updates and every table, against Rails |
| `bin/compare-access DATABASE` | who may see what, at each level of trust, against Rails |
| `node test/studios.mjs DATABASE` | the pages in Chromium with showcase's own scripts |
| `node test/people.mjs DATABASE` | adding, editing, finding and removing someone in Chromium, and a judge's settings |
| `node test/entries.mjs DATABASE` | entering a couple in Chromium, changing it, scratching and restoring it |
| `bin/unchanged entries -- $(bin/sample)` | that saving any entry's form as it's given changes nothing. Rails isn't asked: it's what a form should do |
| `node test/judging.mjs DATABASE` | a judge scoring in Chromium, and what's saved |
| `node test/live.mjs DATABASE` | live updates, through the real Navigator (built from `~/git/navigator`, which needs Go) |
| `bin/compare --browser heat -- $(bin/sample)` | the same pages and scores from the JavaScript build, as a judge's browser answers and sends them, against Rails |
| `node test/offline.mjs DATABASE` | a judge's browser with the network gone, silent, losing answers, or asking for a password (`BROWSER=webkit` for Safari's engine) |
| `bin/compare studios -- $(bin/sample --all)` | the same against every live event: for the end of an area |

`bin/sample` picks the smallest live event with each feature that matters, an old schema, and two at
random by date. **Before porting an area, add its features there**, and what to ask in `bin/areas/`.
Everything works on copies. No event data is committed.

Until showcase has the fixes in `showcase-patches/entries.patch`, `bin/compare entries` has to be asked of a copy that does:
clone showcase, apply the patch, copy `db/index.sqlite3` and `app/assets/builds` into it, and name it in `SHOWCASE`. (`bin/sample`
reads the live events, so run that without `SHOWCASE`.) `bin/test` says that entries differ until then.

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

- After a save that fails, the edit page lists a pair that was added with it. Rails shows the list from before.
- Removing a studio sends one live update for all its scores, where Rails sends one for each. They all replace the same thing.
- The studio list can be drawn without Event Staff (studio 0). Rails answers 500.
- Forms are accepted by where they come from (`Sec-Fetch-Site`, or `Origin`), not by a token.
- A browser without import maps is found by asking it, not by its name and version.
- The "forbidden" and "not found" pages are plain text for now.

- Taking an option back from someone names them and returns to the option's list. Rails leaves out the name and goes
  to a page that isn't there.
- Scratching someone's heats scratches all of them. Rails says so too, but skips any whose entry is no longer valid, such as
  after their type was changed.
- The box for a judge who dances is answered with whom they avoid, not with everything about them: the page reads no more.
- A page to go back to after editing someone has to be on this site.
- Back numbers are given even if two people of one type have the same name but for spaces ("Doe, Jane" and "Doe,Jane", from
  before names were tidied). Rails then gives nobody a number, and doesn't say so. Two live events have this.
- The list of couples works when someone has no age or level. Rails answers 500. Two live events have this.
- An entry that can't be saved leaves everything as it was. Rails keeps the heats it had added before one went over a limit on dances.
  The form comes back with what was typed.
- A page to go back to after saving an entry has to be on this site.
- The form for a new entry without anyone named is answered 400.
- For a date without a year, nobody is offered a day to come or leave by. Rails offers that day of the coming year.

Not done yet:

- A student's page has no link to their recordings: it has a token that only Rails can make. (Phase 5.)
- Files belonging to removed recordings stay on disk. Rails removes them in a job. (Phase 5.)
- A film behind the counter is sent whole. Safari asks for parts and won't play it. (Phase 5, with songs.)
- A notice isn't seen if the next page is one that Rails draws.
- While another program is writing to the database, the server waits up to five seconds and answers no one else.

## Problems found in showcase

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

Fixed here, and not in showcase yet (`showcase-patches/entries.patch` has the fixes and their tests):

- Changing an entry's level, age or partner deletes its solos. If it has nothing but solos, or no heats, the save also fails with a 404.
- Changing only the level or age unschedules every heat: the couple's own heats count as a clash with themselves.
- Saving an entry in a competition that's been split drops it from the competition, even if nothing was changed. The form has a box for
  the whole, which was empty for someone in a part, and a part isn't in the form at all. Nine of the ten events with splits do this;
  the tenth goes by the agenda.
- Saving the form unchanged also changes: the instructor of two students, if theirs is from a studio that's no longer paired; the
  level of two professionals, to the highest; and who pays, from half each to the first studio.
- An event that doesn't keep ages sends none, so saving gives the entry another age. It's then another entry, which loses its solos.
- Pressing Tab on a box in the form puts the word "Tab" in place of its tick, and saves as no heats. Space does the same. This is in showcase's
  script, which is used here too, so it's not fixed here until showcase has it.

Not changed:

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

## Different on purpose

- If a couple who isn't in a final is dropped on one who is, Rails redraws the list as they were entered. Here
  it stays as they're ranked. No page asks for that.
- The emcee's page names the song but has no player: this app doesn't serve the files yet.
- The heat list doesn't refuse browsers too old for showcase's offline scoring (Rails answers 426).
- `/scores/ID/heats` sets the browser up and goes to the usual pages. In showcase it's a second set of pages.
- Scores from a browser are told of as they change. The same mark given again isn't, and feedback taken back is.
