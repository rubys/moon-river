# Plan

**Goal:** replace showcase with one MoonBit program that can be trusted. Stopping early with clear lessons would also be a useful result.

**Phases 1 to 5 are done**: one event can be put together, danced, judged and printed without Rails. What each showed is in [LESSONS.md](LESSONS.md).

## Next

6. **The index**: locations, users, events and hosts. It includes moving events between hosts, and every host knowing where each event is.
   - Copies of events in the cloud, and hosts that say how that's going, from a server and from Cloudflare: built, as in "Where an event is, and moving it", below. Tried only with events that are made up, and not switched on for any real one. What was built before this, where one copy replaced another, is gone.
   - A model in Quint of moving an event between hosts that run this app: done, in `models/moving.qnt`. showcase isn't in it yet: its sync replaces what's in the cloud without looking.
   - Moving, between servers: built, as below, with a program for the admin's machine that only decides (`moon-river --admin`). Then the rest of what that machine does: asking hosts how they are, telling someone, fetching copies and writing `db/`.
   - Then a way in that knows where every event is, so that addresses stay the same, and moving to and from Cloudflare.
   - Then what moving needs in the schema and at showcase, in both apps.
   - Then the admin's pages, designed again and not copied. The first is the calendar: how many events there were last weekend, how many there are next weekend, and which aren't home yet. Then events, hosts, studios and people. An event can be put on any host, with either app. What's still as in showcase is compared with it. There's one index database, so sample its locations, users and events, and compare the configuration that's made from it.
   - What a studio's owner can do by themselves, on the admin's machine. Making an event is done, and saying who has access to a studio: to all of its events, and not one by one, for now. To do, in this order:
     1. Starting an event from another, as part of making it, and while it's still empty. Then Clone goes, as it overwrites what's there and needs both events on one host.
     2. An event's name and dates, in the event and in the index together. Its address stays. And a second event in a year where the only one is called Showcase, whose address stays as well.
     3. Cancelling an event, which takes it off the lists and keeps its data, and bringing it back.
     4. Going back to an earlier copy: a move to a new turn that starts from that copy, after the event as it is has been kept, so that this can be undone too. `models/moving.qnt` first. To settle before that: scores that were given offline, and arrive after it.
   - On hold until the administration is finished: a question box for owners, answered by a small language model that has a guide and a few things it can look up. `assistant/` has the guide and the questions to try it with. When it can look things up, the guide's "You can't see their event" has to change, as does what it says of Clone when that goes.
   - Also what's left of an event: some JSON pages, emailing invoices, waking the print server.
7. **Checks of its own**, as comparing with showcase will say less once pages change:

   | Part | Method |
   |---|---|
   | Placements, rankings, money totals | `moon prove` where practical, properties for the rest. Rules 5 to 8 are proved; 9 to 11 aren't |
   | Scheduling, table seating | properties |
   | Offline scoring | properties, and a Quint model |
   | Moving events between hosts | a Quint model (done, `bin/model`), before the code |
   | Forms, access rules, database changes | unit tests |
   | Pages | a few browser tests of the main tasks |

   Each rule is a plain sentence that a person who runs events can check. Every test must be seen to fail. Keep showcase's answers for the sample, outside git, before it goes.
8. **Changes to the pages**, only after 7.
9. **Switching over** (and `/robots.txt` as showcase has it, so that people can find the front page, the studios and the documentation): a real event with showcase ready to take over, then new events, then the older ones, then the schema and its migrations. Then showcase, Rails and Navigator go. The first event can come before 7 and 8 are finished.

## Decided

- New features only here. showcase gets a table of hosts (written and pushed, though the live index hasn't been migrated yet), a one-way handover of events with a way back, and fixes that a live event needs.
- An event is on one host, named in the index: a region of Fly.io, a server, or Cloudflare. Moving it is an edit that's then applied. New events go to a default host, probably Cloudflare in time.
- **An event isn't moved to a host until that host has been seen to send events home**, to the admin's machine, at the latest once the event has been quiet for a while.
- **No event is moved, and nothing large is changed, while it's under way.**
- What a new admin needs in the schema or in how showcase works goes into both apps until showcase is retired. Everything else is only done here.
- An event is recovered from a copy that's a few minutes old. The log has what was sent since, and `bin/rebuild` can ask for that again, but nothing depends on it. See the next part.
- In the end every host knows where every event is, serves its own, and sends the rest on.
- Servers are deployed to with Kamal, Cloudflare with `wrangler`. There's a Dockerfile. Kamal also needs a clean stop when it's told to, and a switchover that's been tried.
- PDFs are made by Typst, spreadsheets by `xlsx/`. No Chrome.
- Moon River runs without Navigator. While both run, showcase (with Navigator) and Moon River are separate apps on Fly.io, and each event is in one of them. Navigator, in front of showcase, may hand one event's requests to the other app (`fly-replay`), so that addresses people have go on working: to be tried.
- So these are for Moon River to do before a real event: copying what's saved somewhere safe, stopping cleanly, and headers that let browsers keep scripts and pictures.
- Live updates come from Moon River itself. The way to have Navigator send them stays until showcase goes. More pages can follow, one at a time: a page is told that something changed, and asks for itself again.
- SQLite is the only database, until there's a clear need for another.

- Storage is Tigris. Once Moon River takes over it's showcase's own bucket, so that songs are where an event says also if it goes back to showcase. Until then it's a fork of that, which can be changed without changing the original. **Only one program writes the index.**
- Whoever looks after it is told on the phone, with Pushover for now, and it will be more than one person. What's sent names a host and what's wrong, and never an event or a person. Copies are kept at home as well.

## Where an event is, and moving it

A first design, to be made better as better ways are found. It's for one failure at a time.

**Copies.** A host puts a copy of an event that has changed in the cloud, at most five minutes after the first change that isn't there yet, and when it's told to stop. Each is a new object, and none ever replaces another. Losing a host loses at most what wasn't sent, and going back to before a mistake is choosing an older copy.

**Health.** A host says how many events have changes that should have been sent, and for how long. All of Cloudflare is one host: events there that have something unsent are in one short list, so that the others needn't be woken. An event that's idle, however long, isn't waited for. The admin's machine asks every few minutes, and tells someone if a host is in trouble or doesn't answer.

**The admin's machine** decides which host has an event, and tells whoever asks, over HTTPS. It also fetches the copies, keeps them for longer, and removes old ones from the cloud, which hosts never do. It's the only one that writes what showcase reads for an event that's here (`db/`). While it can't be reached nothing is moved, and hosts go on with what they were last told.

**Turns.** Each time an event goes to another host it has a new turn, with a number, and a folder in the cloud for that turn. So a host that was cut off and comes back can't put its copy in the way of anyone's. The event is the newest copy of its turn or, before there's one, the copy that the turn started from.

**Moving:**

1. The admin's machine says that the event is being moved, where to, and the new turn.
2. The old host takes no more changes, sends what's left, and says which copy is the last.
3. The new host loads exactly that copy, and says that it's ready, with which.
4. The admin's machine says that it's the new host's, *from that copy*. Only then does the new host take changes, and only if that's the copy it has. The old host sends people there.

It can be cancelled until step 4. If the old host can't be reached the move can be forced: step 2 is left out, and the new host takes the newest copy it finds. A copy that turns up later in a turn that's over is told of. While the old host hasn't heard, people who reach it can still change things there. Both are kept, and a person has to choose.

**One address.** A Worker (`front/`) passes each request to the host that has the event. Hosts say when they haven't got it, so what the Worker knows needn't be new.

**Cloudflare** is a host like the others, but it can't wait for an answer. It's told that there's news, and asks.

Every decision has a number, so that what's late or was meant for an earlier move is left alone.

## Undecided

- Whether events run on servers, on Cloudflare as Durable Objects, or both. `object/` is the second, to be tried with a real event that's over. The idea is that an event's object is only there while the event is: it's fetched from the cloud when it's first asked for, and saved there, checked and cleared once it's over. What people see before they sign in would be plain files.

## Risks

- MoonBit is young: versions are pinned, and SQLite, HTTP and templates are behind interfaces of our own.
- `moon prove` is experimental, and takes numbers to be unlimited, so a proof doesn't rule out overflow.
- It has never been used at an event, or with many people at once.
