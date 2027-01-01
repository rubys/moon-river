# Working on Moon River

Moon River runs ballroom dance competitions. It's a port, to MoonBit, of a Rails app, showcase, that it will replace.
**Correctness comes first**: MoonBit was chosen so that code written by an LLM can be trusted. A check that can fail is worth more than an argument that the code is right.

| For | Read |
|---|---|
| What it does, for the people who'd use it | `README.md` |
| Setting up, checks, proofs, where things are | `docs/DEVELOPING.md` |
| What's ported, and where it differs from showcase, with reasons | `docs/SHOWCASE.md` |
| What comes next, and what's decided | `docs/PLAN.md` |
| What went wrong before, and how it was found | `docs/LESSONS.md`; read the part for the area you're in |

## Rules

- **Never commit event data or a real person's or studio's name**, in code, tests, docs or commit messages. `bin/invent` makes events up.
- **Work on copies of databases.** The server changes the one it's given.
- New features go here, not in showcase.
- Until showcase is retired it owns the schema, and changes only add to it: showcase has to be able to open every event.
- Don't deploy anything, or change a server, unless asked to. (Pushing to showcase's `main` deploys it to rubymini, so that needs a yes as well, once or standing.)
- A difference from showcase is either a mistake or written down in `docs/SHOWCASE.md` with its reason.
- Each phase ends with what it showed, good and bad, in `docs/LESSONS.md`. Don't give times or sizes that weren't measured.
- Commit to `main`, and push once the checks pass. CI runs on every push: see that it's green.

## Which checks

Shell variables for these come from `. bin/env`.

| After changing | Run |
|---|---|
| Anything | `bin/moon check`, `bin/moon fmt`, `bin/build` |
| `app/`, `scoring/` or `offline/` | `bin/build-offline` too, or the browser goes on with the old code |
| `app/views/` | `bin/build`, which compiles templates to `app/views_gen.mbt` (not committed) |
| Code that several areas use | the areas that use it: look for callers. `bin/areas/` lists what each one asks for |
| One area | `bin/compare AREA -- $(bin/sample)` (areas are the files in `bin/areas/`), and its `node test/AREA.mjs DATABASE` |
| A form | `bin/unchanged` for it: saving a form as it is must change nothing |
| Who may do what | `bin/compare-access DATABASE` |
| `placing/` | `bin/prove` |
| The log, or `web/sent.mbt` | `node test/logs.mjs DATABASE`, `test/log.mjs` and `test/cloudflare-home.mjs` |
| `object/home.mjs`, `object/shell.mjs`, or `moving/` | `bin/build-object`, then `node test/cloudflare-moves.mjs DATABASE` too |
| Who can sign in: `server/login.mbt`, or passwords in `server/decide.mbt` | `node test/passwords.mjs DATABASE` |
| People's own pages on the admin's machine: `server/resets.mbt`, `server/mail.mbt`, `app/password.mbt` | `bin/build-object`, then `node test/resets.mjs DATABASE` |
| Sending email: `server/smtp.mbt`, `server/mail.mbt` | `node test/mail.mjs DATABASE` |
| `server/create.mbt`, `app/new_event.mbt`, or how hosts hear of a new index (`Events::renew`) | `bin/build-object`, then `node test/create.mjs DATABASE` |
| Who may use a studio's events: `server/access.mbt`, `app/studio_access.mbt`, or how Cloudflare hears of it (`hear_index` in `object/shell.mjs`) | `bin/build-object`, then `node test/access.mjs DATABASE` |
| `front/`, `server/pages.mbt`, or what a host says when it hasn't got an event | `bin/build-object`, then `node test/front.mjs DATABASE` and `test/pages.mjs` |
| `moving/`, `server/moves.mbt` or `server/decide.mbt` | `node test/moves.mjs DATABASE`. If what can happen changes, `models/moving.qnt` first, and `ruby test/moving.rb` |
| Before a push (build first: neither does) | `bin/ci alone` and `bin/ci showcase`, as CI does |
| The end of an area | every live event: `bin/compare AREA -- $(bin/sample --all)` |

See each new test fail once, without the change that it's for.

## Traps

- **A comparison can match and say little.** Read the counts: how many databases, how many "old schema" (skipped), how many answers. With a showcase that has the
  `hosts` table, every event is skipped.
- Compare one area at a time when they share copies: each changes the event for the next.
- Browser tests use fixed ports, so don't run the same one twice at once, or `bin/ci` beside `bin/test`.
- `bin/moon` allows one run at a time.
- `bin/moon check --target` can leave `*/pkg.generated.mbti` files. They aren't committed.
- Placements only show on printed score sheets: compare `print`.
- MoonBit: `sort_by` doesn't keep ties in order, `compare` on strings puts shorter ones first (use `lexical_compare`), and derived JSON writes 64-bit integers as strings.
- In proofs, recursive functions in `.mbtp` lose their definitions without a word, and `to` and `end` are taken. `docs/LESSONS.md`, "A first proof", has the rest.
