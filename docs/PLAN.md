# Plan

**Goal:** replace showcase with one MoonBit program that can be trusted. Stopping early with clear lessons would also be a useful result.

**Phases 1 to 5 are done**: one event can be put together, danced, judged and printed without Rails. What each showed is in [LESSONS.md](LESSONS.md).

## Next

6. **The index**: locations, users, events and hosts. It includes moving events between hosts, and every host knowing where each event is.
   - Sending events home, from a server and from Cloudflare: built, and tried only with events and a cloud that are made up. Next it's tried with the real cloud, as far as the admin's machine and back, with an event that doesn't matter.
   - Then a model in Quint of moving an event, with the two rules below: nothing saved may be lost, and no event may be open for changes in two places. The admin's machine can change a copy too, and showcase's sync replaces what's in the cloud without looking.
   - Then what moving needs in the schema and at showcase, in both apps.
   - Then the admin's pages, designed again and not copied. The first is the calendar: how many events there were last weekend, how many there are next weekend, and which aren't home yet. Then events, hosts, studios and people. An event can be put on any host, with either app. What's still as in showcase is compared with it. There's one index database, so sample its locations, users and events, and compare the configuration that's made from it.
   - Also what's left of an event: some JSON pages, emailing invoices, waking the print server.
7. **Checks of its own**, as comparing with showcase will say less once pages change:

   | Part | Method |
   |---|---|
   | Placements, rankings, money totals | `moon prove` where practical, properties for the rest. Rules 5 to 8 are proved; 9 to 11 aren't |
   | Scheduling, table seating | properties |
   | Offline scoring | properties, and a Quint model |
   | Moving events between hosts | a Quint model, before the code |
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
- An event can be made again from a copy and what was sent since. So this app is to keep, beside each event and not in the log, every change that was asked for, with what it was given that can't be worked out again (new rows' numbers, how judges were dealt), and send that home with the event. This comes before a real event.
- In the end every host knows where every event is, serves its own, and sends the rest on.
- Servers are deployed to with Kamal, Cloudflare with `wrangler`. There's a Dockerfile. Kamal also needs a clean stop when it's told to, and a switchover that's been tried.
- PDFs are made by Typst, spreadsheets by `xlsx/`. No Chrome.
- Moon River runs without Navigator. While both run, showcase (with Navigator) and Moon River are separate apps on Fly.io, and each event is in one of them. Navigator, in front of showcase, may hand one event's requests to the other app (`fly-replay`), so that addresses people have go on working: to be tried.
- So these are for Moon River to do before a real event: copying what's saved somewhere safe, stopping cleanly, and headers that let browsers keep scripts and pictures.
- Live updates come from Moon River itself. The way to have Navigator send them stays until showcase goes. More pages can follow, one at a time: a page is told that something changed, and asks for itself again.
- SQLite is the only database, until there's a clear need for another.

## Undecided

- Whether events run on servers, on Cloudflare as Durable Objects, or both. `object/` is the second, to be tried with a real event that's over. The idea is that an event's object is only there while the event is: it's fetched from the cloud when it's first asked for, and saved there, checked and cleared once it's over. What people see before they sign in would be plain files.

## Risks

- MoonBit is young: versions are pinned, and SQLite, HTTP and templates are behind interfaces of our own.
- `moon prove` is experimental, and takes numbers to be unlimited, so a proof doesn't rule out overflow.
- It has never been used at an event, or with many people at once.
