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

## Phase 2: judging (in progress)

- **Decided:** a judge who enters the same score again means it. The copy in their browser remembers,
  and sends it, so it survives someone else changing or deleting it. A property covers it, with the
  second entry before an upload, during one, and before a restart.
- `bin/rows` writes a type for each table from `db/schema.rb`, and finding, inserting and updating are
  written once. Studios' model and actions went from 502 lines to 407. What's left is mostly the form
  and queries, so Rails is still much shorter there.
