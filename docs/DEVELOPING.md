# Developing Moon River

It's written in [MoonBit](https://www.moonbitlang.com/). One set of code is compiled to a native server, one process per event, on a SQLite database per event,
and to JavaScript, so that a judge's browser can go on scoring without a network.

- [Set up](#set-up)
- [Checking](#checking)
- [Proofs](#proofs)
- [Layout](#layout)
- [Scoring without a network](#scoring-without-a-network)

## Set up

The pages' stylesheets and scripts still come from [showcase](SHOWCASE.md), and the checks compare with it, so both need a checkout
of it, in `~/git/showcase` or wherever `SHOWCASE` says. Needs Ruby with showcase's gems, Node, Apache's `htpasswd` (macOS has it) and the `sqlite3` command.

1. MoonBit, in this folder and not your home directory: install the version in `.moon-version` with
   `HOME="$PWD/.toolchain/home"` set, so that `.toolchain/home/.moon/bin/moon` exists. `bin/moon` runs it.
   Then `bin/moon update`, for the list of packages. (`.moon-version` is moon's own; the one to ask the installer
   for is the compiler's, `1.0.0-rc3+59b6157b9`.)
2. `npm --prefix test install`, then `npx --prefix test playwright install chromium`.
   To try Safari's engine as well: `npx --prefix test playwright install webkit`.
3. Typst: put it in your path, or in `.toolchain/bin/typst`.
4. showcase's stylesheets, scripts and documentation: `bin/assets DATABASE`, and again when they change there, or `live/` does here.

```sh
bin/build && bin/build-offline
bin/invent /tmp/events
RAILS_DB_VOLUME=/tmp/events RAILS_APP_DB=2027-invented bin/moon-river --no-login
```

then open http://127.0.0.1:3000/studios. That's a made-up event. **The server changes the database it's given**, so with a real event, give it a copy.

`. bin/env` sets `TYPST`, `PLAYWRIGHT_BROWSERS_PATH` and `SHOWCASE` to what's in `.toolchain/`, if it's there: a `bin/typst`, `browsers/` and
`showcase/`. `bin/test` and `bin/ci` do that themselves.

### The showcase to compare with

showcase has since been given a table that says where each event runs, and an event without that table is skipped as having an old schema. So compare with
the commit that CI does, `SHOWCASE_REF` in `.github/workflows/ci.yml`, in a checkout of its own:

```sh
git clone ~/git/showcase .toolchain/showcase
git -C .toolchain/showcase checkout --detach c9f8e970
cp ~/git/showcase/db/{index.sqlite3,deployed-showcases.yml} .toolchain/showcase/db/
(cd .toolchain/showcase && bundle install && npm ci && bin/rails tailwindcss:build)
```

Its index is a copy of the real one, with people's names in it. It's ignored by git, as everything in `.toolchain/` is.

### Running it

It runs on Linux (x86-64) as well, built there in the same way, and needs only the C library, OpenSSL 3 (for WebSockets, and for the cloud)
and `htpasswd` (Ubuntu's `apache2-utils`). Without Ruby there, copy `app/views_gen.mbt`, `head.html` and `public/` to it, and
instead of `bin/build` run what that does after `bin/templates`.

The server reads the environment Navigator gives Rails: `RAILS_APP_DB`, `RAILS_DB_VOLUME`,
`RAILS_APP_OWNER`, `RAILS_APP_SCOPE`, `RAILS_RELATIVE_URL_ROOT`, `RAILS_LOCALE`, `RAILS_CABLE_PATH`,
`RAILS_STORAGE`, `RAILS_PROXY_HOST`, `BUCKET_NAME`, `AWS_*`, `TURBO_CABLE_BROADCAST_URL`, `SHOWCASE_LOGO`, `PAPERSIZE`, `PORT`, and `FLY_*`.
With `EVENTS_FROM`, it serves every event in an index instead of one, as a trial (`server/events.mbt`). That's a folder with `index.sqlite3` and the
events, or `cloud` for the bucket that `BUCKET_NAME` and `AWS_*` name. **A folder's events are used where they are, and changed**, so it should be one that can be
refreshed from elsewhere, with the server stopped: it would go on using the files it has open. With `RAILS_DB_VOLUME`, each is copied there when it's first asked for, and the
folder is only read. Events from the cloud are always copied, to a new temporary folder unless `RAILS_DB_VOLUME` is set, and nothing goes back unless there's a `HOST` (see "Copies of events in the cloud").
`EVENTS_OPEN` is how many to keep open, 100 if it isn't set.
There's also a demo, at `/demo/`, that asks for no password. It starts from `public/demo.db`, which `bin/assets` makes, and again once nobody has asked for it for `DEMO_IDLE` milliseconds, an hour if that isn't set.
Its copy is never among a folder's events.

`RAILS_STORAGE` is the folder with songs and other files that were sent, as showcase keeps them. Without it they aren't found, unless there's a key to the
cloud. Files that are added go into that folder, and stay there when the events are refreshed.

```sh
RAILS_STORAGE=~/git/showcase/storage EVENTS_FROM=~/git/showcase/db bin/moon-river --no-login     # then http://127.0.0.1:3000/
```

Live updates come from this server, at `cable` under each event's address, unless `TURBO_CABLE_BROADCAST_URL` is set: then Navigator holds the pages' WebSockets, and is told what
to send them (`server/live.mbt`). Every open page is a connection, so the limit on open files (`ulimit -n`) has to be more than the pages there may be. Past it, new ones wait.
The pages' scripts for this are in `live/`, and take the place of showcase's when `bin/assets` is run. `LIVE_PING` is the time between pings, in milliseconds.

The log goes to standard output, a line of JSON each (`server/log.mbt`): every request but for scripts and pictures that were found, what goes wrong here or in a browser, and anything that takes over a second.
A request's lines have the same `request_id`. `LOG=problems` leaves out the requests, and `LOG=sql` adds every query, without its values.
A request's line has the number of queries and the seconds they took (`queries`, `query_time`), and the `reason` if it failed. If a form was refused, that says only so, as the page may name people.
Every line has the `build`, which is the commit that `bin/build` found (`-dirty` if there was more), or what `BUILD` says, and on Fly.io the `region`.

`TYPST` names the program that makes PDFs, if it isn't `typst` in the path. It listens on
127.0.0.1 unless `LISTEN` is another address, such as `0.0.0.0` for a proxy on another machine, and asks for a password unless it's given `--no-login`, which it
refuses on any other address. Someone who's signed in on this machine itself may see everything, as in showcase. That goes by where the connection is from, and by `X-Forwarded-For` if there is one.

PDFs are made by [Typst](https://typst.app), 0.15 or later. A path ending in `.typst` answers with a template
and its data, for showcase's print server (`smooth-pdf`), which Navigator sends `.pdf` to. Without one in front,
this server runs Typst itself. There's no web page behind a PDF as there is in showcase, so the print
server can't fall back to Chrome. The templates in `typst/` are showcase's `app/typst`; `bin/compare print` fails if
they, the fonts or the pictures differ.

### An image, and a trial on Fly.io

```sh
bin/assets DATABASE && bin/build-offline                      # public/ and head.html, which the image takes from here
docker build --platform linux/amd64 --build-arg BUILD=$(git describe --always --dirty) -t moon-river .
test/image.sh moon-river                                      # with an event that's made up, or a DATABASE where showcase isn't
```

`BUILD` is for the log, and `fly deploy` takes the same `--build-arg`. `.dockerignore` lists what may go in, and leaves out everything else, so that no event gets into an image. `test/image.sh` looks for some too.

`fly.toml` is for a host of the trial below, `fly`: one machine that stays on, with a disk that grows as showcase's does. Its storage and the admin's machine are the trial's. It needs these secrets:
`AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, from `./user fly` on the trial's machine, and `ADMIN_KEY`, from `bin/key host fly`.
Every start fetches the index again, which says who may sign in. If that can't be fetched, the one on the disk has to do, and the log has an `ERROR`.
**An event that's changed there without having been moved there is only a trial's copy**, lost when it's fetched again, and a banner on its pages says so. (Without `HOST` and the disk, any of this works with a key that can only read, and then that goes for every event.)

The image starts as root to give Moon River its disk, which Fly.io makes root's, and goes on as `moon` (`bin/as-moon`).

### A trial that's all on one machine

`trial/` is for a machine with Docker and nothing to lose: Moon River twice, as two hosts, `a` and `b`, the admin's machine, and storage of its own (Versity's S3 gateway, which keeps each copy as a file under `s3/`), so that nothing there can reach a real event. The rest is run in `/srv/trial` on that machine:

| | |
|---|---|
| `./setup` | makes the storage, a key for it that's nowhere else, and an empty bucket |
| `trial/deploy root@MACHINE` | from here: sends what's committed, builds the image there, does `setup`, and starts both hosts if there are events |
| `./hosts` | adds the hosts to the index in the trial's own storage, and gives `a` and `b` every other event. The other scripts do this too |
| `./open` | has `proxy` answer for each part over HTTPS, by a name in DNS: the admin's machine at `MACHINE`, `a.MACHINE`, `b.MACHINE`, and the storage at `showcase.s3.MACHINE`. `trial/deploy` does this too |
| `admin-elsewhere` | a file with the address of the admin's machine, if that's another one (`admin/`). Then it isn't started here, and the hosts here ask that one |
| `./user NAME` | makes a key to the storage for a machine that's elsewhere, and writes it out: it can read everything, and add copies and logs, but change nothing else |
| `./logs find 2027/boston` | looks through the logs of all of them, which `logs` collects each minute (`bin/logs`) |
| `./refresh` | fetches everything from the cloud, and **starts the trial over**. It needs `tigris.env`, with a key that can only read: `FROM_ID=`, `FROM_SECRET=` and `FROM_BUCKET=`, a line each |

`trial/invented root@MACHINE DATABASE`, from here, adds an event that's made up, `2027/invented`, and a user who can only sign in to that, for trying changes.
`trial/move root@MACHINE 2027/boston b`, from here, moves an event there (see "Moving events").

Only `proxy` (`kamal-proxy`) is open to the world, on ports 80 and 443, which the firewall has to let in. Docker has to be set to publish others on 127.0.0.1 only, as it goes round a firewall: `"ip": "127.0.0.1"` in `/etc/docker/daemon.json`, and the same in `default-network-opts`. The hosts can also be looked at through a tunnel, `ssh -L 3001:127.0.0.1:3001 -L 3002:127.0.0.1:3002 root@MACHINE`: `a` is at 3001 and `b` at 3002. Each sends whoever asks for one of the other's events there.
**Songs don't play there yet**: a browser is sent to the storage for them, and it can't reach that.

### Copies of events in the cloud

With `HOST`, this server is the host of that name in the index's `hosts`, for `moon-river`, and **the events that the index has on it are copied to the cloud when they change** (`server/home.mbt`). It needs `EVENTS_FROM=cloud`, a key that can write and list, and
`RAILS_DB_VOLUME` on a disk that stays: what hasn't been sent when a machine ends is sent when it's back. Other events are as in a trial, and so are all of them without `HOST`. **The trial on Fly.io has none, and its key can't write.**

Each copy is a new file, `history/2027-boston/1-iad/000042.sqlite3`: the event, the host's turn to have it (see "Moving events"), and a number that goes up. **None is ever replaced or removed.**
On Tigris, a bucket that's in many places (Global) only keeps to that, and only shows what's newest, for requests that say `X-Tigris-Consistent: true`. Everything here says so (`strictly` in `server/cloud.mbt`), and the stand-in in `test/bucket.mjs` refuses what doesn't. A browser that's sent there for a song can't.
A machine without the event starts from the last of them or, if there's none, from `db/2027-boston.sqlite3`, which is never written. So nothing reaches showcase or the admin's machine this way yet.

| | |
|---|---|
| `SEND_AFTER` | how long after the first change that isn't there a copy is sent, 300000 ms if it isn't set |
| `LATE_AFTER` | how long after it that's a problem, 900000 ms |
| `RETRY_AFTER` | the first wait after a failure, 10000 ms. It doubles, up to 5 minutes |

Told to stop, it sends everything first, for up to 25 seconds, so Fly.io's `kill_timeout` has to be 30 or so then.

**`/health`** says how that's going, to anyone, so without names. It answers 200 if all is well and 503 if not:

| | |
|---|---|
| `events` | how many this host has to send. A trial has none, and only says `ok` |
| `unsent`, `oldest` | how many have something that isn't in the cloud yet, and for how many seconds the first has. An event that nobody changes isn't among them |
| `overdue` | how many of those are late |
| `doubts` | how many found a copy that they hadn't sent. Something else is this host too, or began from an older copy. Both are kept, the log has an `ERROR`, and a person has to look |
| `failing` | on Cloudflare: how many didn't answer someone, and still don't |

### The log, kept

A host that sends copies (above) also keeps its log: every line goes to its disk first, in `RAILS_DB_VOLUME/logs`, and to the cloud every minute and when it's told to stop, as `logs/iad/2027-01-30/153000123-KEY.jsonl.gz`. A file that's begun gets a name that nobody else has, and none is replaced. So does the admin's machine, as `admin`.

These lines have more than what's printed: **what each request sent** (`sent`, `sent_as`), what of that was left out (`left_out`: secrets, files, and anything over 200,000 characters), and `order`, which only goes up. A line about a copy says up to which `order` that has everything. **They have people's names in them, and what they pay, so they need the same care as events.** What's printed doesn't have what was sent, as it may go elsewhere.

| | |
|---|---|
| `LOG_AFTER` | milliseconds from a line until it's sent: 60000. Copies of events are five minutes apart, so if a disk is lost the log has more |
| `log` at `/health` | how old the oldest line is that isn't in the cloud, in seconds. It's 503 if that's more than `LOG_AFTER` and `LATE_AFTER` together |
| the disk | up to 500 MB waits there while the cloud can't be reached. More than that isn't kept, and it says so |
| on Cloudflare | each event keeps its own, in its object, and only for what may have changed something, as each line is a row written. The rest is in Cloudflare's logs. How late it is isn't told at `/health` yet |

`bin/logs collect --every 60` fetches them to a machine that keeps them, with a key that can only read, and `bin/logs find` looks through them there. `bin/logs prune 30` removes files older than 30 days from the cloud, if the same are here, and needs a key that may.

```sh
bin/logs find 2027/boston --changes --since 2027-01-30T14:00     # who sent what, in order
bin/logs find --problems --host iad                              # what went wrong
```

**If a host is lost with its disk**, an event's last copy may be five minutes old, and the log may have more. `bin/rebuild COPY.sqlite3 history/2027-boston/1-a/000042.sqlite3 logs/a/2027-01-30/*.gz` takes that copy and asks again for everything that came after it. It writes a new file, and says what was answered differently and what the log hasn't got. A person has to decide which of the two to go on with.

### Moving events

`moon-river --admin` is the admin's machine: it decides which host has an event, and tells the hosts, which ask it (`server/decide.mbt`). **There's one, and it needs a disk that stays**, `RAILS_DB_VOLUME`, where `moving.sqlite3` has every decision there was.
If that were put back to how it was earlier, hosts would take its next decisions for old ones, and they say so in their logs. What an event does next is in `moving/`, and the same as in `models/moving.qnt`.

| For | |
|---|---|
| the admin's machine | `ADMIN_KEY` (16 letters at least), a key to the cloud, and the index there, for its events and its hosts. An event that's new in the index is where that says. For the others, what was decided counts. The index is read when it starts, and never written |
| each host | `ADMIN_URL` and the same `ADMIN_KEY`, besides what's needed for copies (above). Without `ADMIN_URL`, the index says what a host has, and nothing moves |
| a host's address | `address` in the index's `hosts`. People who ask another host for an event are sent there |

```sh
export ADMIN_URL=https://... ADMIN_KEY=...     # and jq has to be there
bin/move                          # who has how many events, what's being moved, and copies that came late
bin/move 2027/boston frankfurt    # moves one, and waits until it's there
bin/move 2027/boston cancel       # while it isn't there yet
bin/move 2027/boston frankfurt force    # its host is gone. What that hadn't sent is missing
```

To empty a host, move its events one after another, as `bin/move` does: asked for all at once, each is closed until its turn comes.

While it moves, an event can be looked at and not changed: whoever tries is told that nothing was saved, and the judges' app keeps what it has and sends it later. A host that can't reach the admin's machine goes on with what it was last told.
**After `force`**, a host that wasn't really gone may still have taken changes. They're in a copy of its own, and once it's sent the admin's machine says so, in its log and at `/health`, until someone has looked (`bin/move EVENT seen`).

`/health` on the admin's machine is 503 if a move takes longer than `MOVE_LATE_AFTER` (300000 ms), or if there are late copies, which it looks for every `LOOK_AGAIN_AFTER` (60000 ms).

**Passwords** are changed on the admin's machine too (`POST /passwords`, with its key). It keeps the change, tells the hosts with the rest of the news, and puts it in the index in the cloud for those that start later. Cloudflare is told as it is of moves, and has it count for the events that were moved there, not for one that was put there by hand.

**Someone who forgot theirs** is shown the way to `/password/reset` when they can't sign in. They say who they are, are sent a link by email, and choose a new one with it. The front passes `/password/reset`, `/password/verify` and the pages for a studio's owner (below) on to the admin's machine, and nothing else of it.
A link works once, for an hour. What's kept of it can't be used. Nobody is sent more than one a minute, or five an hour.

| Setting | For the admin's machine |
|---|---|
| `MAIL_SERVER` | `HOST` or `HOST:PORT` (465): a mail server that emails are handed to, over TLS from the start, with `MAIL_USER` and `MAIL_PASSWORD`. It's tried three times |
| `MAIL_DIR` | instead of that, a folder where each email is put, as a file (`.eml`), and nothing is sent. Whoever can read them can use the links that are in them. Without either there are no emails |
| `MAIL_ONLY` | the user ids that may be written to, with commas between, or `*` for everyone. It has to be there if there are emails |
| `MAIL_FROM` | who they're from: `NAME <ADDRESS>`. It has to be there with `MAIL_SERVER` |
| `MAIL_REPLY_TO` | an address that answers go to, if not there |
| `MAIL_TRUST` | a file of certificates to go by, in place of the system's, for a mail server that has its own |

**Events are made** on the admin's machine as well, by a studio's owner: `/studios/KEY/request`, which the front passes on. They sign in with their own password there. What's asked for is kept, an empty database (`public/demo.db`, with its name and day) is put in `db/`, the index in the cloud has the event, and then it's decided that `NEW_EVENTS_ON` has it. If that's interrupted it goes on when the admin's machine starts again. Without `NEW_EVENTS_ON`, a host in the index, there's no such page.
Hosts are told that the index is another one, fetch it, and go on with what it says: events, and who may come in. What something else has changed in it counts from then on too.

**Who has access to a studio's events**, its owner says at `/studios/KEY/auth`, in the same way. It counts for all of them. Someone who has an account is added by user id or email address. Someone who hasn't gets one, with their address in small letters as the user id and a password that nobody knows, and is sent a link to choose their own, which works for a week (`MAIL_DIR` and `MAIL_ONLY` as above). What's changed is kept, and then it's in the index in the cloud, with what's changed of passwords and events. Servers hear of it as of any other index. Cloudflare has each of its events look who may come in now (`hear_index`).

**It can run on a machine at home**, and move between two of those: `admin/` has what that needs. `admin/deploy USER@MACHINE` builds it there, `admin/hand-over USER@FROM USER@TO` stops it on one and starts it on the other with everything it knows, and `admin/site.conf` is for the Apache that the world reaches, in front of it. Two must never run at once, as each would say who has an event, so a folder that was handed over is marked, and the program doesn't start from it. Events go on meanwhile.

Not built yet: moving to and from showcase, writing `db/` for showcase, removing old copies, and pages for the rest of this.

### The front

`front/` is a Worker on Cloudflare that has the one address people know, and passes each request on to the host that has the event. It asks the admin's machine who that is (`/where`), and goes on with what it was last told if that can't be reached.
What it knows may be old. A host that hasn't got the event does nothing with the request and says so (`X-Event-Not-Here`), and then the front asks again and sends it to the right one. So while an event moves, people only wait.

- A form whose answer is lost is never sent twice. The page says that it may not have been saved.
- More than 8 MB isn't kept for a second try, so a large file sent during a move is refused, and says so.
- **What's the same for everyone, the front answers by itself**, so it's near to whoever asks and there when nothing else is. The files that pages are made with are uploaded with it. The pages about all events and the documentation it keeps (in `KEPT`), as the admin's machine makes them.
  `/where` says which version of those is right: a digest of what they're made from, without people's passwords. So a new studio or event is on them within half a minute of being in the index that the admin's machine has.
- The demo, and a file that the front hasn't got, come from the first host that has it.
- Events that are showcase's aren't passed to showcase yet: a host shows them as a trial.

**Keys for machines that are elsewhere** are made from `ADMIN_KEY` by `bin/key`: `bin/key host NAME` is a host's `ADMIN_KEY`, only for its own news and reports, and `bin/key front` is the front's `FRONT_KEY`, only for where events are and for the pages that it passes on.

To deploy it: `bin/build-object`, which makes the files that are uploaded, then `wrangler deploy` in `front/`, and once `bin/key front | wrangler secret put FRONT_KEY` there. `front/wrangler.jsonc` says where the admin's machine is.

### On Cloudflare

`bin/build-object` builds `object/worker.js`, and `object/assets`, which it's served with. `object/wrangler.jsonc` says how it's set up. There's a Worker in front, an object that knows which events are there and who may sign in to them, and an object for each event, with its database.
An event isn't woken for someone who can't come in, or while pages are open on it and nothing changes. PDFs, workbooks, songs and recordings aren't there yet, and neither are the map and the studios' pages.

It has the events that are put there, one at a time:

```sh
bin/cloudflare key                                            # once: makes .cloudflare/key, and says how the Worker is given it
bin/cloudflare load 2026/boston                               # from ~/git/showcase/db, or another folder; it's read back and compared
bin/cloudflare list                                           # what's there, and whether it's home
bin/cloudflare home 2026/boston                               # from now on it's copied to the cloud when it changes
bin/cloudflare download 2026-boston FILE                      # a database that showcase can open
bin/cloudflare compare FILE FILE
bin/cloudflare erase 2026-boston FILE                         # if FILE is a copy of it as it is now
```

**It can also be a host that events are moved to**, as `cloudflare`, with `ADMIN_URL`, `HOST_KEY` (`bin/key host cloudflare`) and the secrets that a server has for its copies. The rules are the same code (`moving/`), and `object/home.mjs` does what `server/moves.mbt` does.
Nothing there can wait for news, so the admin's machine says when there is some (`/_moon/stir`), and it's asked each minute too. An event that comes is loaded and compared, value for value, before it's said to be ready, and is erased with its people once it's another host's and all of it has been sent.
What was put there by hand isn't touched, and has to be erased before the event itself can come. With `ADMIN_URL`, `home` below isn't for use.

Without that, an event there is only sent home after `home`, which refuses unless the index has it on a host of the kind `cloudflare`, and what's there is the same as what's in the cloud. The Worker then needs the secrets that a server does, and the settings above.
The Worker answers `/health` for all its events, from one list. An event is on it from its first change that isn't in the cloud until that's there, so none has to be woken to know. The list isn't what decides: if it can't be reached, a change is saved and sent all the same.

`MOON_RIVER_URL`, or a line in `.cloudflare/url`, says where it is. Without the key, or if the Worker has none, there's no such page.
**The names and password hashes that go with an event are only those of people who could be let in to it** when it's loaded, and they're erased with it. Someone who's given leave later, or a studio that's added later, needs it erased and loaded again.

## Checking

For every push, GitHub runs `bin/ci alone` (formatting, unit and property tests, proofs) and `bin/ci showcase` (every area against showcase, who may see what, and the browser tests). Both run here too. They use
two events that `bin/invent` makes up, so no real event is needed, or ever sent. What they can't tell is how odd real events are: before anything goes live, run what follows on those.

`bin/test` builds, then runs all of these but the last and the two on other machines, side by side. It takes several minutes.

| Check | What it says |
|---|---|
| `bin/moon test` | the framework, prices as Rails reads them, and the offline sync's properties, natively and in JavaScript |
| `bin/compare studios -- $(bin/sample)` | pages, redirects, notices, live updates and every table, against Rails |
| `MOON_RIVER_HOST=rubix2 MOON_RIVER=bin/remote bin/compare ...` | the same, with this app on another machine, such as one with Linux |
| `bin/build-object`, then `MOON_RIVER=object/serve.mjs bin/compare ...` | the same, with this app on Cloudflare, in its runtime on this machine. Starting an event from another, documentation, downloading the database, printing and recordings aren't there, and the judges' offline download says 11 for Rails' 11.0. `bin/ci showcase` builds it and compares some areas |
| `MOON_RIVER=object/serve.mjs bin/compare-access DATABASE` | who may see what there, against Rails |
| `node test/cloudflare.mjs DATABASE` | who gets in there, live updates while the event sleeps, and loading, downloading and erasing one. Rails isn't asked |
| `node test/cloudflare-moves.mjs DATABASE` | events that move to and from Cloudflare, in its runtime, while they're used, and with everything that can go wrong on the way |
| `node test/mail.mjs DATABASE` | handing emails to a mail server that's made up: what's said there, trying again, and that the password only goes to the right one |
| `node test/access.mjs DATABASE` | a studio's owner says who may use its events: who may say so, people who are known and new, that it counts on servers and on Cloudflare, and what's interrupted. After `bin/build-object` |
| `node test/create.mjs DATABASE` | a studio's owner makes an event: who may, what it starts as, that it's there at once wherever it's asked for, and what's interrupted. After `bin/build-object` |
| `node test/pages.mjs DATABASE` | what the front answers by itself: the same as a host has, new when the index is, and there when nothing else can be reached. After `bin/build-object` |
| `node test/resets.mjs DATABASE` | someone who forgot their password: the link, who may have one and for how long, and that it counts on a server and on Cloudflare. After `bin/build-object` |
| `node test/passwords.mjs DATABASE` | a password that's changed on the admin's machine: hosts have it while they run, and it isn't lost or undone |
| `node test/front.mjs DATABASE` | the front, in Cloudflare's runtime, before hosts of its own: moves while it's used, hosts and an admin's machine that are gone, and what each key is for |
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
| `node test/live.mjs DATABASE` | live updates in Chromium, through the real Navigator (built from `~/git/navigator`, which needs Go), or with `--alone` through this server's own WebSockets |
| `node test/sockets.mjs DATABASE` | those WebSockets with four events and 600 pages: who's told what, how soon, and what happens when a connection is lost, silent or refused, or the server is away |
| `bin/compare --browser heat -- $(bin/sample)` | the same pages and scores from the JavaScript build, as a judge's browser answers and sends them, against Rails |
| `node test/offline.mjs DATABASE` | a judge's browser with the network gone, silent, losing answers, or asking for a password (`BROWSER=webkit` for Safari's engine) |
| `ruby test/moving.rb`, `bin/model [CHANGES DECISIONS LOSSES WAITING]` | the model of moving an event, `models/moving.qnt`: every order in which things can happen, up to those limits. The first also takes each safeguard away and sees a rule broken. Needs Java 21 or later, and `npm --prefix test ci` for Quint, which fetches what it runs on the first time |
| `bin/from-log EVENT LOG > REQUESTS.json`, `REPLAY=REQUESTS.json bin/compare replay -- EVENT.sqlite3` | a real day: what was sent to an event, from showcase's log, sent again to both apps, from a copy of the event as it was before. **The requests are event data.** It also shows whether an event can be made again from a backup and a log |
| `bin/compare-index` | the map, all the events, and those of each year and studio, against Rails, and that studios are on the maps where showcase drew them |
| `node test/index.mjs DATABASE` | from the map to a studio, an event and its front page in Chromium, and the keys between them |
| `node test/settings.mjs DATABASE` | Summary, each tab of Settings, the lists of ages, levels and dances, and starting an event from another, in Chromium |
| `node test/standings.mjs DATABASE` | the pages of scores that Summary links to: ties, pro heats, links, how a final's places were worked out, and following the judges, in Chromium |
| `node test/feedbacks.mjs DATABASE` | the editor of feedback buttons: naming, abbreviating, dragging, and what judges get, in Chromium |
| `node test/docs.mjs DATABASE` | the documentation: every link in it and to it, without signing in, in Chromium |
| `node test/log.mjs DATABASE` | what's logged, here and from browsers, what isn't, and that nobody has to be reading it |
| `node test/logs.mjs DATABASE` | the log that's kept: what's in it and what isn't, that it all gets to the cloud whatever goes wrong, that it's fetched and searched, and that an event's last copy and the log make the event again |
| `node test/moves.mjs DATABASE` | moving events between three hosts and the admin's machine, each a program with a disk of its own: planned, cancelled and by force, while the event is changed, and with programs, disks and storage failing in no order |
| `node test/home.mjs DATABASE`, `node test/cloudflare-home.mjs DATABASE` | copies of events in a stand-in for the cloud (`test/bucket.mjs`): what's sent and when, that no change is lost and no copy replaced, with faults and ends in no order, and what's said of its health |
| `node test/many.mjs DATABASE` | many events from one program: each answers as a program of its own would, while others are asked, and keeps its own changes; who may see which; and fetching from a stand-in for the cloud. `--from DIR` for every event in a folder, which is only read |
| `bin/compare studios -- $(bin/sample --all)` | the same against every live event: for the end of an area |

For the browser tests, `DATABASE` can be the first event that `bin/invent DIR` makes, which suits them all, or a real one: `bin/test` shows how to choose.

`bin/sample` picks the smallest live event with each feature that matters, an old schema, and two at
random by date. **Before porting an area, add its features there**, and what to ask in `bin/areas/`.
Everything works on copies. No event data is committed.

A comparison that skipped events says so: read how many databases were compared, and how many were "old schema", not only that they match.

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
`opam install --switch=moonprove why3.1.7.2`. It also needs `cvc5` (1.5.0, from its GitHub releases) in `.toolchain/provers/`. Z3 5.5.0 can ignore its own time limit and hang, so `bin/prove` ends it after a minute.

## Layout

- `web/`: the framework. Requests, forms, uploads, escaped HTML, cookies. Knows nothing of showcase.
- `db/`: SQLite as a trait, transactions, prices in cents.
- `rows/`: a type for each table, written by `bin/rows` from showcase's `db/schema.rb`, and how to find,
  insert and update them.
- `app/`: the program itself. `routes.mbt` is every route, `access.mbt` who may use them, `views/` the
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

The judging pages aren't written twice: `app/` is compiled to JavaScript as well, and a service worker answers with it, from a copy of the tables that judging reads.
A judge starts at `/scores/ID/heats`, and **Stop**, on the heat list, puts the browser back as it was, unless something hasn't been sent. What they've done is sent after each page and score, and every 15 seconds while there's something to send.

- To try it on a real device, `bin/try DATABASE` serves a copy of an event with a password of its own, for an https
  proxy to stand in front of.
- The site must be `https` (or `localhost`): browsers allow this nowhere else.
- The download and the upload are showcase's (`/offline/ID/data` and `/changes`), so Rails can check both.
- Callbacks, starting a heat and everything else still need the network.
- A final opened without a network uses the callbacks this browser last had from the other judges.
- If a judge scores the same couple on two devices, the last to send is kept.
