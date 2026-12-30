# Moon River

Moon River runs ballroom dance competitions: showcases, where students dance with their teachers and are
scored by judges. It takes an event from the first entry to the last invoice, in a web browser.

**It isn't ready to use for a real event yet.** Nearly everything below works, but no event has been run on it,
and events can't be created in it yet. See [What's missing](#whats-missing).

## What it does

**Before the event**
- Studios enter their own students, teachers and guests, and what each couple will dance: heats, solos, formations and multi-dance competitions.
- You set the dances, age groups, packages, meal options and prices. Studios get invoices, and you record what they've paid.
- It makes the schedule. Nobody is on the floor twice at once, people who shouldn't meet don't, and heats stay within the size you set.
  Then you drag heats to where you want them, and undo what you didn't mean.
- It seats everybody at tables, keeping studios together, and shares couples out among the judges.

![Tables, by studio, with how many are seated at each](docs/images/tables.png)

**During the event**
- Judges score on a tablet, phone or laptop. Callbacks choose who's in a final, and finals are placed by the skating system.
- **Judging goes on when the wifi doesn't.** See below.
- The emcee, the DJ and a screen in the ballroom follow along, heat by heat. The DJ has everyone's music in one list.
- Judges can record what they'd tell a student, who hears it afterwards from a link.

![A judge's page for a heat of closed waltz, with a mark for each couple](docs/images/heat.png)

**On paper, and afterwards**
- PDFs of heat books, a heat sheet for each person, back numbers, labels, score sheets, certificates and invoices.
- Spreadsheets of everything, and the event's whole database, which is one file that's yours to keep.

(The people in these pictures are made up.)

## When the wifi goes

A judge opens their page once on the device they'll use. From then on, their heats and scores are kept in that browser, and it doesn't matter whether there's a network. Marks are sent whenever there is one, and a line at the bottom of the page says whether everything has been sent.

- It needs a site with `https`, as browsers allow this nowhere else.
- Judging one heat after another works without a network. Starting heats, and seeing other judges' callbacks as they come in, doesn't.
- If a judge scores the same couple on two devices, the last to send is kept.

## Can it be trusted?

A wrong place or a lost mark can't be put right on the day, so this is what most of the work goes into:

- The rules for who is ahead in a dance are [proved](docs/DEVELOPING.md#proofs), for any marks that judges could give, and not only tested.
- Scheduling, seating and scoring without a network are tried on thousands of random events, against rules that must always hold.
- It gives the same answers as [showcase](https://github.com/rubys/showcase), which has run hundreds of real events, wherever [it's meant to](docs/SHOWCASE.md).

## What's missing

- Creating events, and managing who may sign in and where each event runs. There's a map and a list of events, and a new event can start from the settings of another.
- Sending invoices by email.
- A way to install it. For now it's built from source: see [Developing](docs/DEVELOPING.md#set-up).
- A real event. It has been tried by hand on a Mac and an iPad.

[The plan](docs/PLAN.md) says what comes next.

## More

- [Developing Moon River](docs/DEVELOPING.md): building it, checking it, and how it's put together
- [Moon River and showcase](docs/SHOWCASE.md): the program it replaces, how far along that is, and what differs
- [Lessons](docs/LESSONS.md): what was learned on the way, good and bad

## License

[MIT](LICENSE), as showcase is.
