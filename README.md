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
| Who may see what | ported for those routes, compared with Rails |
| Judging: the heat list, its settings and QR code | ported, compared with Rails |
| Judging: a heat in every style, ballrooms that rotate, and opening a final | ported, compared with Rails |
| Saving scores, comments, feedback and ranks | ported, compared with Rails and tried in a browser |
| Callbacks, the counter, the emcee's Start Heat, and live updates | ported, compared with Rails and tried in browsers through Navigator |
| Offline scoring | the sync, on a stand-in page; joining it to the judging pages is next |
| The rest of a studio's pages: solos, invoices, heat sheets, scores, labels, and JSON | not yet: Navigator should send these to Rails |

## Set up

Needs Ruby with showcase's gems, Node, Apache's `htpasswd` (macOS has it) and the `sqlite3` command.

1. MoonBit, in this folder and not your home directory: install the version in `.moon-version` with
   `HOME="$PWD/.toolchain/home"` set, so that `.toolchain/home/.moon/bin/moon` exists. `bin/moon` runs it.
2. `npm --prefix test install`, then `npx --prefix test playwright install chromium`.
3. showcase's stylesheets and scripts: `bin/assets DATABASE`, and again when they change there.

```sh
bin/build
RAILS_DB_VOLUME=~/git/showcase/db RAILS_APP_DB=2025-boston bin/moon-river --no-login
```

then open http://127.0.0.1:3000/studios. **That changes the event's real database**: copy it first to try things.

The server reads the environment Navigator gives Rails: `RAILS_APP_DB`, `RAILS_DB_VOLUME`,
`RAILS_APP_OWNER`, `RAILS_APP_SCOPE`, `RAILS_RELATIVE_URL_ROOT`, `RAILS_LOCALE`, `RAILS_CABLE_PATH`,
`RAILS_STORAGE`, `TURBO_CABLE_BROADCAST_URL`, `SHOWCASE_LOGO`, `PAPERSIZE`, `PORT`, and `FLY_*`. It listens on
127.0.0.1 only, and asks for a password unless it's given `--no-login`.

## Checking

`bin/test` runs all of these but the last, in under a minute.

| Check | What it says |
|---|---|
| `bin/moon test` | the framework, prices as Rails reads them, and the offline sync's properties, natively and in JavaScript |
| `bin/compare studios -- $(bin/sample)` | pages, redirects, notices, live updates and every table, against Rails |
| `bin/compare-access DATABASE` | who may see what, at each level of trust, against Rails |
| `node test/studios.mjs DATABASE` | the pages in Chromium with showcase's own scripts |
| `node test/judging.mjs DATABASE` | a judge scoring in Chromium, and what's saved |
| `node test/live.mjs DATABASE` | live updates, through the real Navigator (built from `~/git/navigator`, which needs Go) |
| `node test/offline.mjs` | scoring with the network gone, silent, or losing answers |
| `bin/compare studios -- $(bin/sample --all)` | the same against every live event: for the end of an area |

`bin/sample` picks the smallest live event with each feature that matters, an old schema, and two at
random by date. **Before porting an area, add its features there**, and what to ask in `bin/areas/`.
Everything works on copies. No event data is committed.

## Layout

- `web/`: the framework. Requests, forms, uploads, escaped HTML, cookies. Knows nothing of showcase.
- `db/`: SQLite as a trait, transactions, prices in cents.
- `rows/`: a type for each table, written by `bin/rows` from showcase's `db/schema.rb`, and how to find,
  insert and update them.
- `app/`: showcase itself. `routes.mbt` is every route, `access.mbt` who may use them, `views/` the
  templates (`bin/templates` compiles them), `lower.mbt` a table made by `bin/oracle`.
- `scoring/`: a judge's scores, and the sync between their browser and the server.
- `native/`, `server/`: SQLite's C library, HTTP, logins, files. `offline/`: SQLite's WebAssembly and
  the service worker.
- `props/`: the sync's properties, run natively and in JavaScript.
- `standin/`: a page to try the offline half on. Phase 2's judging pages replace it.

Templates are ERB with MoonBit inside. Text is escaped unless its type is `Html`, and a template can't
run a query: it only shows what it's given.

## Differences from showcase

Meant, and allowed for in the comparison:

- After a save that fails, the edit page lists a pair that was added with it. Rails shows the list from before.
- Removing a studio sends one live update for all its scores, where Rails sends one for each. They all replace the same thing.
- The studio list can be drawn without Event Staff (studio 0). Rails answers 500.
- Forms are accepted by where they come from (`Sec-Fetch-Site`, or `Origin`), not by a token.
- A browser without import maps is found by asking it, not by its name and version.
- The "forbidden" and "not found" pages are plain text for now.

Not done yet:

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

Not changed:

- The edit form offers a default professional and a default guest package, but `studio_params` permits neither, so choosing one does nothing.
- For a new studio, `cost_override` runs after the studio is built, so it clears nothing. The form's script hides this by disabling the fields.
- In three old events, studio names stored with a trailing space can't be found by name, so those studios can't be paired.
- `User.studios_owned` puts the signed-in name into its SQL as text.
- A solo without dancers shows `[]` for its names. Here it's blank.
- The callbacks page goes by a dance's name, so when a competition is split, which gives the parts the same
  name, only the last is listed. Here all are, with the heat and, if they share it, the part's name. Three live
  events have such dances.
- It also writes heat 12 as 12.0, and lists the judges in no set order.
- A picture behind the counter doesn't show if its file name has a `)`. Seven live events have one. Here the
  address doesn't have the name in it.
- On the counter, a formation whose solo has no lead or follow starts with "&".
- An event can't be saved while its counter picture is of a kind no longer accepted. Sydney's in 2023 is a
  Photoshop file, so starting a heat does nothing there. Here it works.
- Taking back the last thing in a score isn't sent to open score pages, which go on showing it. The same here.

## Different on purpose

- If a couple who isn't in a final is dropped on one who is, Rails redraws the list as they were entered. Here
  it stays as they're ranked. No page asks for that.
- The emcee's page names the song but has no player: this app doesn't serve the files yet.
- The heat list doesn't refuse browsers too old for showcase's offline scoring (Rails answers 426).
