# Moon River and showcase

[showcase](https://github.com/rubys/showcase) is a Rails app that has run ballroom competitions for years. Moon River is a port of it, meant to replace it.
Until then both run, as separate apps, and each event is in one or the other: they use the same SQLite database, so an event can be moved to this one, and back. It mustn't be open for changes in both.

- **New features are added here only.** showcase gets what a live event needs, and what it takes to hand events over.
- **showcase still has the schema and its migrations.** Until it's retired, changes only add to the schema, so that it can open any event.
- **What it does is evidence, not the definition of correct.** Where the two differ, find out which is right, and write the reason below.
- What was wrong in showcase was fixed there, one commit for each, and its history says what and why.

## What's ported

| Area | State |
|---|---|
| Studios: list, page, new, edit, pair, unpair, remove | ported, compared with Rails |
| People: the lists, a person's page, the form with its packages, options, tables and questions, removing or scratching, back numbers, and a judge's settings | ported, compared with Rails and tried in a browser |
| Entries, solos, formations, multi-dances, dances, and categories with the agenda | ported, compared with Rails and tried in a browser |
| Heats: making them (Redo), the agenda by heat, moving, renumbering, undoing, scratching, scheduling late ones, the form for a heat, and who's over the limits | ported, compared with Rails and tried in a browser |
| Prices: packages, options and their questions, the event's own prices, discounts by age, and who has what | ported, compared with Rails and tried in a browser |
| Tables, the event's and each option's: seating everybody, arranging and renumbering, one table's form, moving people, the lists by table and by studio, the public list and its QR code | ported, compared with Rails and tried in a browser |
| Payments: what each person has paid | ported, compared with Rails and tried in a browser |
| Who may see what | ported for those routes, compared with Rails |
| Judging: the heat list, its settings and QR code | ported, compared with Rails |
| Judging: a heat in every style, ballrooms that rotate, and opening a final | ported, compared with Rails |
| Saving scores, comments, feedback and ranks | ported, compared with Rails and tried in a browser |
| Everything that Publish prints, as PDFs: back numbers, labels, heat sheets, heat books, invoices, score sheets, guest passes, table lists, staff, question answers and the DJ's list | ported: the same templates and data as showcase, compared with Rails. Their web pages were only for Chrome to print, so here those addresses go to the PDFs |
| Callbacks, the counter, the emcee's Start Heat, and live updates | ported, compared with Rails and tried in browsers, through Navigator and without it |
| Scoring without a network: the judging pages, answered by the judge's own browser | ported, compared with Rails and tried in Chromium, in Safari's engine, and by hand on a Mac and a real iPad |
| Certificates: a template that's uploaded, with each student's name on it | ported: the same template and data as showcase, compared with Rails and tried in a browser |
| What Publish exports: the event's and the judges' spreadsheets, comments, names and studios, and the database | ported, compared with Rails for every live event |
| The Publish page, its QR code, the heats that anyone may see, and what people answered to questions | ported, compared with Rails for every live event and tried in a browser |
| Judges: who's there, and sharing couples out among them | ported, compared with Rails for every live event |
| Judges' recordings, and the page where a student hears them | ported, compared with Rails for every live event and tried in a browser with a made-up microphone |
| A studio's solos | ported, compared with Rails |
| JSON of people, studios, solos and such; emailing an invoice; the list of heats without scores | not ported: nothing in showcase leads to them |
| An event's front page | ported, compared with Rails and tried in a browser |
| Summary, and every tab of Settings; the lists of ages, levels and dances; resetting heats and scores | ported, compared with Rails for every live event and tried in a browser |
| The editor of feedback buttons that Advanced links to | ported, compared with Rails and tried in a browser |
| Scores while judging goes on: by level, age and studio, for professionals and instructors, and in multi-dances | ported, compared with Rails for every live event and tried in a browser |
| How a competition's places were worked out (Calculations) | ported, compared with Rails for every live event that has finals, and tried in a browser |
| Starting an event from another (Clone) | ported, compared with Rails and tried in a browser |
| The map with the studios, a studio's events, a year's, and all of them | ported, compared with Rails for every studio and year, and tried in a browser. Only with `EVENTS_FROM` |
| The documentation, at `/docs/` | showcase's own, made by Rails when `bin/assets` is run: every page compared, and every link followed. A change there is here once that's run again |
| Choosing a new password by email | redesigned, on the admin's machine (below) |
| A studio's owner makes an event | redesigned, on the admin's machine (below) |
| A studio's owner says who has access to its events | redesigned, on the admin's machine (below) |
| Studios' and users' accounts otherwise, regions, and the rest of the index | not yet |

## Differences

These are meant, and allowed for in the comparison.

### In general

- After a save that fails, the edit page lists a pair that was added with it. Rails shows the list from before.
- Removing a studio sends one live update for all its scores, where Rails sends one for each. They all replace the same thing.
- The studio list can be drawn without Event Staff (studio 0). Rails answers 500.
- Forms are accepted by where they come from (`Sec-Fetch-Site`, or `Origin`), not by a token.
- A browser without import maps is found by asking it, not by its name and version.
- The "forbidden" and "not found" pages are plain text for now.

### A forgotten password

- The page asks for a user id or an email address. Showcase has a list of every user id, for anyone to see.
- The answer is the same whether there's such a person or not, and whether they were sent anything.
- Two people with one address are sent an email each.
- A link works for an hour. Showcase's works until it's used. It's longer, and only a digest of it is kept.
- It says where to go afterwards, which can only be a page here. Showcase's can be any address.
- The new password is asked for twice, and nothing else about the person can be changed there. It counts within seconds, so there's no progress to show.
- The email has no logo.

### Who has access to a studio

- It counts within seconds, and no event is interrupted.
- Someone is added by a user id or email address. Showcase has a list of every user of every studio to choose from.
- Someone who has no account gets one, and an email with a link to choose a password. In showcase an account has to be made first, by someone who may do everything.
- Adding someone saves it. In showcase they're put on the list, and then it has to be saved.
- The page has who may come in, and the owner. Showcase adds owners of studios that take part in any of its events, to be checked.
- A form only changes who's on the page. Showcase takes any user's number.
- Anyone may try an address and see whether there's an account by it, if they own a studio.

### Making an event

- It's there when the form is answered. Showcase says to allow two minutes, and shows how far it is.
- It starts with the name and the date that it was given, where showcase's is called Showcase and has none.
- It starts on the host that's set for new ones, not on the nearest or where the studio's others are.
- An event of one day has that day for a date, and not from that day to the same.
- A name without a letter or digit that an address can have gives `event`. Showcase refuses it, as it has no key.
- Refused, and not by showcase: an end before the start, a year that's far off, a name whose database is there already, and a second event in a year where the only one has the key `showcase`. That one's address and its database's name would change, and here nothing can rename them yet.
- The form sent twice makes one event.

### Copies of events in the cloud

- An event is copied within five minutes of a change. Showcase does it once it's been quiet for 15 minutes, or its machine stops, so an event that's being danced isn't copied until there's a pause.
- Each copy is a new file, in `history/`. Showcase replaces the one that's in `db/`, whatever is there. **Showcase doesn't see these copies.** The admin's machine is to put the last one in `db/`, for the events that are here.
- A host says at `/health` whether anything is late. Showcase doesn't say.
- An event is moved while it's in use, and can be looked at meanwhile. Showcase's own way loses what wasn't saved, and moving back can put an older copy in the place of a newer one.

### Live updates

The same pages are live as in showcase, and the messages are the same. How they get there is this server's own when Navigator isn't in front.

- A page that loses its connection keeps trying. Showcase's tries once, after three seconds, so a server that was away for longer left a counter on the old heat until someone loaded it again.
- It catches up when it's back: with the heat that's on, and by asking for the scores if they changed since it had them. That goes for a page someone goes back to, as well. Showcase's shows what was missed only when something else changes.
- A connection that's gone without a word is noticed, by the server and by the page. Showcase's page waits on it for good.
- A page asks for its scores once at a time, and again if there was no answer. In showcase two answers could come in the wrong order, and the older one stay.
- Pages are told that scores changed once a second at most, always including the last change. With Navigator, it's for each one.
- If several heats are started at once, the one that's saved is the one that's shown last.
- A page is only told about its own event. Navigator lets anyone ask for any event's. Neither asks who it is: there's only the heat that's on, which anyone may see, and when scores changed.
- A page that has heard nothing for 45 s asks whether it's still connected. On Cloudflare the event may be asleep, and is only woken when there's something to do.

### The log

- A line for each request and one for what goes wrong, by the names that Navigator and Rails use. Rails writes several for each request, and every query with the values in it.
- Passwords, tokens and the links to students' recordings are left out of addresses.
- What was sent is only in the log that's kept, and not where it's printed. Showcase prints it. No line is lost when there are many at once, as they're on the disk first.
- What goes wrong in a browser is told once: showcase's page reports that a report couldn't be sent, over and over while there's no network. A promise that fails says why; showcase's says `{}`.

### The front page, and the index

- The maps' studios come from the index each time, by the same projections. In showcase they're there once the maps have been drawn again.
- Regions aren't on the map, and have no pages: what becomes of them is still to be decided. Up from a studio's page goes to the map, and from a year to all the events.
- There are no buttons for a new event, passwords or administration yet. 
- The demo, at `/demo/`, is there when many events are served. It's emptied when it's next asked for after an hour without anyone, rather than when that hour is up. It keeps no songs or pictures, as anyone could fill the disk.
- `/robots.txt` asks crawlers to stay away from everything, as these are trials. Showcase lets them have its front page, the list of studios and the documentation.
- The front page doesn't say that another server should be used, or that a browser is too old.

### People, and who may see what

- Taking an option back from someone names them and returns to the option's list. Rails leaves out the name and goes
  to a page that isn't there.
- Scratching someone's heats scratches all of them. Rails says so too, but skips any whose entry is no longer valid, such as
  after their type was changed. The same goes for scratching an entry.
- The box for a judge who dances is answered with whom they avoid, not with everything about them: the page reads no more.
- A page to go back to after editing someone has to be on this site.
- Back numbers are given even if two people of one type have the same name but for spaces ("Doe, Jane" and "Doe,Jane", from
  before names were tidied). Rails then gives nobody a number, and doesn't say so. Two live events have this.

### Entries, solos, formations and multi-dances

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

### Heats and dances

- Redo that swaps a heat for availability and then swaps it back leaves it as it was. Rails says it was updated.
- The form for a new heat, and a heat's own page, aren't here. Nothing links to them: heats are added in an entry's form.
- A page to go back to after saving a heat has to be on this site.
- After a heat is removed from the form in which it's edited, it goes back to the person. Rails sends the browser to an address that's empty.
- Two students without an instructor (14 live events have some) are asked for one when their heat is saved. The form then has their partner as before. Rails adds a blank to that menu.
- Dances can be dragged past one whose name isn't valid. Rails says it was moved, and it isn't. No live event has one.

### The agenda, prices and payments

- When a category can't be saved, its parts are left alone too. Rails has made or removed them by then.
- A new category sent without any fields is answered 400.
- Locking works for an event or category that isn't valid for another reason, such as a counter with an old kind of file (one live event), or
  two categories with one name. Rails says that it did, and didn't.
- Prices can be saved for an event whose counter has an old kind of file (one live event). Rails refuses, for the file.
- A package is given to people who aren't valid for some other reason, such as a student without a level. Rails counts them, and doesn't.
- Summary counts someone once for each option. Rails counts them twice if it's in their package and also written down for them, with their table.
- Ages and levels can have lines added, taken out or moved, and people and entries keep the ones they have. Rails goes by line number: a line added at the top moves everyone, and saving ages can give everybody the same one.
  One that someone has can't be taken out. Rails can't take out the last where they're numbered from 0, as some events' are.
- Saving the list of dances leaves multi-dances alone. They aren't in the list, so Rails removes them all, with their heats. A dance with a comma or two spaces in its name stays whole. Rails makes several of it, and its heats go.
- Partnerless entries can be allowed in an event that has a Nobody of its own. Rails refused for two of the five live events that do.
- Saving a setting works for an event whose counter has an old kind of file (one live event). Rails refuses, for the file.
- The Staff tab and Advanced don't have Rails' slips in their HTML: a list closed as something else, and a stray `>`.
- The pages of scores that Summary links to:
  - Everyone who ties for the most points at a level or age is shown as the top. Rails shows one of them, whichever comes first.
  - Pro Scores counts every heat. Where professionals dance something in several heats, Rails only has the last (four live events).
  - A studio's share of each mark is out of the marks as they're counted, where a couple's is half for each. Rails rounds the half up first, so the shares can come to more than 100%.
  - Those with the same points are in order of their names, and parts of a competition that are in the same heat in the order they were made. Rails has them in no set order.
  - A competition whose first couple is scratched has its own number. Rails gives it the scratched one, such as -24 (four live events).
  - In a final, each place is under the dance that it's for. Where a couple has none in one of the dances, Rails has the rest of theirs under the wrong ones (one live event).
  - An open Scores by studio doesn't get another set of hints with each update.
- Calculations, for a final:
  - Only the marks of its own couples are told of. Where parts of a competition share a heat, Rails counts the marks of all of them for each (five live events).
  - Couples are called by their back numbers, or by their names where two have the same number. Rails goes by numbers alone, so it leaves out one of the two (one live event).
  - Names are under the right heading where it's Student and Instructor. Rails has whoever leads under Student.
  - The number of dances is how many there are. Rails has how many the first couple has a place in.
  - For a competition without such places it says so on Multi Scores. Rails means to, and fails.
- The editor of feedback buttons:
  - It starts from the names that judges have. Rails starts from two that are a little different (Dance & Frame, and Style), which judges then get when anything is saved.
  - Changing an abbreviation before anything else keeps the names. In Rails every button loses its name.
  - One whose name has no capitals, so no abbreviation, is in the legend in red, to be given one. Rails leaves it out there, and judges can't give feedback until it has one.
  - Dragging an empty place does nothing. In Rails it moves the buttons in between.
  - A button's own page, and the forms to add or edit one by itself, aren't here. Nothing links to them.
- Links to the documentation all go to the one copy, beside the events. Rails' are written in several ways, some of them from where the page is. A page asked for by its file's name, with `.md`, has the look of the others.
- Clone, compared with Rails':
  - It only offers events that the user may use, from the index, and refuses any other. Rails takes any name, and for one that isn't there removes what's here and copies nothing.
  - People are only copied along with their studios and levels, and it says so. The agenda and dances can be copied without them.
  - Pairs of studios, and the level that solos start with, are copied. Rails forgets them. People who sat at a table, or whom someone else pays for, don't stop it. Of two people whose names only differ in their spaces, Rails leaves one out without a word (two live events).
  - It's all or nothing.
- How many a table seats can be saved for an event whose counter has an old kind of file (one live event), as its prices can.
- An amount of $100,000 or more keeps its cents.
- A package's or option's own page isn't here, nor a payment's. Nothing links to them.
- An amount paid is kept in whole cents, which is all the form allows, and a date only as a browser sends it, 2025-03-07. Rails keeps fractions of a cent and guesses at others:
  02/03/2026 is March 2.
- A dance whose name has a space after it (one old event) can be put in a category. In Rails its boxes do nothing.
- Where the event's year was mistyped as 0002 (two live events), a category's form has a box for the day. Rails lists all 740,000 days since.
- Someone with as many closed as open heats of a dance has the closed ones first in its list. Rails has them in no set order.
- For a date without a year, nobody is offered a day to come or leave by. Rails offers that day of the coming year.

### Printing and exporting

- An invoice can't be sent by email. Nothing in showcase links to that page, and it prints the invoice with a Chrome that isn't signed in.
- The Publish page doesn't wake the print server.
- A spreadsheet has a bold heading that stays in sight. Its sheets' names lose what Excel doesn't allow.
- Showcase takes $5 off for juniors in one event of 2024, by its name. Here ages have prices, and that event's old invoices don't have the discount.

### Judging

- If a couple who isn't in a final is dropped on one who is, Rails redraws the list as they were entered. Here
  it stays as they're ranked. No page asks for that.
- The heat list doesn't refuse browsers too old for showcase's offline scoring (Rails answers 426).
- `/scores/ID/heats` sets the browser up and goes to the usual pages. In showcase it's a second set of pages.
- Scores from a browser are told of as they change. The same mark given again isn't, and feedback taken back is.

### Files, songs and recordings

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

## Not done, here or in showcase

- When an entry's partner is changed, whether that's too many heats for the new one isn't checked.
- In a final whose dances are set for each slot, showcase's scoring page and DJ's list can name the wrong dance. No live event has one, and it hasn't been tried here.
