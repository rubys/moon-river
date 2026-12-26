///|
const JUDGE = 1L

///|
const OTHER = 2L

// ---- Generated scenarios: plain data, so QuickCheck can shrink them ----

///|
#derive(Eq, Debug, Shrink)
struct Key {
  heat : Int32
  slot : Bool
  person : Int32
}

///|
#derive(Eq, Debug, Shrink)
struct Given {
  value : Int32
  comment : Bool
}

///|
#derive(Eq, Debug, Shrink)
struct Seed {
  mine : Bool
  key : Key
  given : Given
}

///|
#derive(Eq, Debug, Shrink)
enum Edit {
  Clear(Key)
  Sort(Bool)
  Give(Key, Given)
}

///|
#derive(Eq, Debug, Shrink)
enum Other {
  Change(Int32, Given)
  Delete(Int32)
  Add(Key, Given)
}

///|
#derive(Eq, Debug, Shrink)
struct Scenario {
  before : Array[Seed]
  offline : Array[Edit]
  meanwhile : Array[Other]
}

///|
fn pick(rs : @quickcheck.RandomState, n : Int32) -> Int32 {
  (rs.next_positive_int() % n).abs()
}

///|
fn draw_key(rs : @quickcheck.RandomState) -> Key {
  { heat: 1 + pick(rs, 3), slot: pick(rs, 2) == 1, person: pick(rs, 3), }
}

///|
fn draw_given(rs : @quickcheck.RandomState) -> Given {
  { value: pick(rs, 4), comment: pick(rs, 4) == 0, }
}

///|
/// The same sizes and odds as the Blood tests.
impl @quickcheck.Arbitrary for Scenario with fn arbitrary(_, rs) {
  {
    before: Array::makei(pick(rs, 10), _ => {
      mine: pick(rs, 2) == 0,
      key: draw_key(rs),
      given: draw_given(rs),
    }),
    offline: Array::makei(pick(rs, 8), _ => {
      match pick(rs, 3) {
        0 => Clear(draw_key(rs))
        1 => Sort(pick(rs, 2) == 0)
        _ => Give(draw_key(rs), draw_given(rs))
      }
    }),
    meanwhile: Array::makei(pick(rs, 4), _ => {
      match pick(rs, 3) {
        0 => Change(pick(rs, 20), draw_given(rs))
        1 => Delete(pick(rs, 20))
        _ => Add(draw_key(rs), draw_given(rs))
      }
    }),
  }
}

///|
fn Key::to_key(self : Key) -> @scoring.ScoreKey {
  {
    heat_id: Some(self.heat.to_int64()),
    slot: if self.slot {
      Some(1)
    } else {
      None
    },
    person_id: match self.person {
      0 => None
      1 => Some(3)
      _ => Some(4)
    },
  }
}

///|
fn Given::to_values(self : Given) -> @scoring.ScoreValues {
  {
    value: match self.value {
      0 => None
      1 => Some("1")
      2 => Some("2")
      _ => Some("GH")
    },
    good: None,
    bad: None,
    comments: if self.comment {
      Some("nice frame")
    } else {
      None
    },
  }
}

///|
fn edit(self : @scoring.Store, edits : Array[Edit]) -> Unit raise {
  for e in edits {
    match e {
      Clear(k) =>
        if self.held_by_key(JUDGE, k.to_key()) is Some(h) {
          self.destroy_score(h.id)
        }
      Sort(back) =>
        self.exec("UPDATE judges SET sort = ? WHERE person_id = ?", [
          @db.Text(if back { "back" } else { "level" }),
          @db.int(JUDGE),
        ])
      Give(k, g) => {
        let v = g.to_values()
        match self.held_by_key(JUDGE, k.to_key()) {
          Some(h) => self.give(h, v)
          None => self.create_score(None, JUDGE, k.to_key(), v)
        }
      }
    }
  }
}

///|
fn nth(self : @scoring.Store, n : Int32) -> @scoring.Held? raise {
  guard self.query("SELECT count(*) FROM scores", []) is [[@db.Integer(count)]] &&
    count > 0 else {
    None
  }
  self.held("ORDER BY id LIMIT 1 OFFSET ?", [@db.int(n.to_int64() % count)])
}

///|
fn others(self : @scoring.Store, edits : Array[Other]) -> Unit raise {
  for e in edits {
    match e {
      Change(n, g) =>
        if nth(self, n) is Some(h) && h.values != g.to_values() {
          self.save_score(h.id, h.key, g.to_values())
        }
      Delete(n) => if nth(self, n) is Some(h) { self.destroy_score(h.id) }
      Add(k, g) => self.create_score(None, JUDGE, k.to_key(), g.to_values())
    }
  }
}

///|
fn work(db : @scoring.Store) -> Array[Array[Array[@db.Value]]] raise {
  [
    db.query(
      "SELECT id, heat_id, slot, person_id, value, good, bad, comments FROM scores WHERE judge_id = 1 ORDER BY id",
      [],
    ),
    db.query("SELECT sort, show_assignments FROM judges WHERE person_id = 1", []),
  ]
}

///|
fn everything(db : @scoring.Store) -> Array[Array[Array[@db.Value]]] raise {
  [
    db.query("SELECT * FROM scores ORDER BY id", []),
    db.query("SELECT * FROM judges ORDER BY id", []),
    db.query("SELECT name, seq FROM sqlite_sequence ORDER BY name", []),
  ]
}

///|
fn with_upload(
  open : () -> &@db.Sql raise,
  s : Scenario,
  meanwhile~ : Bool,
  f : (@scoring.Store, @scoring.Store, @scoring.OfflineChanges) -> Bool raise,
) -> Bool raise {
  let mut ticks = 0
  let now = () => {
    ticks += 1
    ticks.to_string().pad_start(9, '0')
  }
  let server : @scoring.Store = { db: { sql: open(), now, }, }
  defer server.db.sql.close()
  let browser : @scoring.Store = { db: { sql: open(), now, }, }
  defer browser.db.sql.close()
  server.create_schema()
  server.exec("INSERT INTO judges (person_id) VALUES (1), (2)", [])
  for x in s.before {
    server.create_score(
      None,
      if x.mine {
        JUDGE
      } else {
        OTHER
      },
      x.key.to_key(),
      x.given.to_values(),
    )
  }
  browser.load(server.snapshot(), JUDGE)
  edit(browser, s.offline)
  if meanwhile {
    others(server, s.meanwhile)
  }
  f(
    server,
    browser,
    @scoring.read_changes(Json(browser.offline_changes(JUDGE)).stringify()),
  )
}

///|
fn holds(db : @scoring.Store, c : @scoring.OfflineChanges) -> Bool raise {
  for s in c.scores {
    let key : @scoring.ScoreKey = {
      heat_id: s.heat_id,
      slot: s.slot,
      person_id: s.person_id,
    }
    let v : @scoring.ScoreValues = {
      value: s.value,
      good: s.good,
      bad: s.bad,
      comments: s.comments,
    }
    let args = [
      @db.opt_int(key.heat_id),
      @db.opt_int(key.slot),
      @db.opt_int(key.person_id),
      @db.opt_text(v.value),
      @db.opt_text(v.comments),
    ]
    if db
      .query(
        "SELECT 1 FROM scores WHERE judge_id = 1 AND heat_id IS ? AND slot IS ? AND person_id IS ? AND value IS ? AND comments IS ?",
        args,
      )
      .is_empty() {
      return false
    }
  }
  true
}

///|
/// The properties, on whatever SQLite `open` gives.
pub fn check_all(open : () -> &@db.Sql raise, count~ : UInt32) -> Unit raise {
  @quickcheck.check(
    (s : Scenario) => {
      with_upload(open, { ..s, offline: [], }, meanwhile=false, (
        server,
        browser,
        c,
      ) => {
        everything(server) == everything(browser) &&
        c.scores.is_empty() &&
        c.cleared.is_empty() &&
        c.settings is None
      })
    },
    count~,
  )
  @quickcheck.check(quiet(open, true), count~)
  @quickcheck.check(during_upload(open, lost=false), count~)
  @quickcheck.check(during_upload(open, lost=true), count~)
  @quickcheck.check(given_lands(open), count~)
  @quickcheck.check(
    (s : Scenario) => {
      with_upload(open, s, meanwhile=true, (server, _, c) => {
        ignore(server.apply_offline_changes(JUDGE, c))
        let once = everything(server)
        server.apply_offline_changes(JUDGE, c).count == 0 &&
        everything(server) == once
      })
    },
    count~,
  )
  @quickcheck.check(
    (s : Scenario) => {
      with_upload(open, s, meanwhile=true, (server, _, c) => {
        ignore(server.apply_offline_changes(JUDGE, c))
        holds(server, c)
      })
    },
    count~,
  )
}

///|
/// The judge goes on scoring while an upload is on its way, as on slow wifi. The browser then starts
/// again from a fresh copy, and after its next upload the server must have the judge's work as they
/// last saw it, with nothing in conflict with itself. `lost`: the upload lands but its answer
/// doesn't, the browser is closed, and the same upload is sent again later.
fn during_upload(
  open : () -> &@db.Sql raise,
  lost~ : Bool,
) -> (Scenario) -> Bool raise {
  s => {
    let half = s.offline.length() / 2
    with_upload(
      open,
      { ..s, offline: s.offline[:half].to_owned(), },
      meanwhile=false,
      (server, browser, c) => {
        let blank = () => {
          ({ db: { sql: open(), now: browser.db.now, }, } : @scoring.Store)
        }
        let snapshot = server.snapshot()
        browser.mark_sent()
        ignore(server.apply_offline_changes(JUDGE, c))
        edit(browser, s.offline[half:].to_owned())
        let again = blank()
        defer again.db.sql.close()
        let old = if lost {
          let scratch = blank()
          defer scratch.db.sql.close()
          again.pick_up(
            scratch,
            JUDGE,
            snapshot,
            Json(browser.offline_changes(JUDGE)).stringify(),
            Json(c).stringify(),
          )
          ignore(server.apply_offline_changes(JUDGE, c))
          again
        } else {
          browser
        }
        let fresh = blank()
        defer fresh.db.sql.close()
        fresh.load(server.snapshot(), JUDGE)
        fresh.take_over(old, JUDGE)
        let same = said(fresh) == said(browser)
        let done = server.apply_offline_changes(
          JUDGE,
          fresh.offline_changes(JUDGE),
        )
        same && done.conflicts.is_empty() && said(server) == said(browser)
      },
    )
  }
}

///|
/// The judge's work without the ids, which may differ while an upload is on its way.
fn said(db : @scoring.Store) -> Array[Array[Array[@db.Value]]] raise {
  [
    db.query(
      "SELECT heat_id, slot, person_id, value, good, bad, comments FROM scores WHERE judge_id = 1 ORDER BY 1, 2, 3, 4, 7, id",
      [],
    ),
    db.query("SELECT sort, show_assignments FROM judges WHERE person_id = 1", []),
  ]
}

///|
fn quiet(
  open : () -> &@db.Sql raise,
  clears_first : Bool,
) -> (Scenario) -> Bool raise {
  s => {
    with_upload(open, s, meanwhile=false, (server, browser, c) => {
      ignore(server.apply_offline_changes(JUDGE, c, clears_first~))
      work(server) == work(browser)
    })
  }
}

///|
/// The old order, which must be caught.
pub fn finds_old_bug(open : () -> &@db.Sql raise, count~ : UInt32) -> Bool {
  try {
    @quickcheck.check(quiet(open, false), count~)
    false
  } catch {
    _ => true
  }
}

///|
/// Every score the judge gives is there after the upload, whatever others did to it, even if it was
/// what the judge had said before. Half are given before an upload and half while it's on its way,
/// with others changing and deleting before the first arrives and again before the second.
fn given_lands(open : () -> &@db.Sql raise) -> (Scenario) -> Bool raise {
  s => {
    let half = s.offline.length() / 2
    let (first, second) = (
      s.offline[:half].to_owned(),
      s.offline[half:].to_owned(),
    )
    with_upload(open, { ..s, offline: first, }, meanwhile=true, (
      server,
      browser,
      c,
    ) => {
      browser.mark_sent()
      ignore(server.apply_offline_changes(JUDGE, c))
      let landed = has_given(server, first)
      edit(browser, second)
      others(server, s.meanwhile)
      let fresh : @scoring.Store = {
        db: { sql: open(), now: browser.db.now, },
      }
      defer fresh.db.sql.close()
      fresh.load(server.snapshot(), JUDGE)
      fresh.take_over(browser, JUDGE)
      // As after a restart, which must not forget them.
      let again : @scoring.Store = {
        db: { sql: open(), now: browser.db.now, },
      }
      defer again.db.sql.close()
      let kept = Json(fresh.offline_changes(JUDGE)).stringify()
      again.pick_up(again, JUDGE, server.snapshot(), kept, "")
      others(server, s.meanwhile)
      ignore(server.apply_offline_changes(JUDGE, again.offline_changes(JUDGE)))
      landed && has_given(server, second)
    })
  }
}

///|
/// Whether the server has the last thing given for each score, unless it was cleared after.
fn has_given(server : @scoring.Store, edits : Array[Edit]) -> Bool raise {
  for i, e in edits {
    guard e is Give(k, g) else { continue }
    let later = edits[i + 1:]
      .iter()
      .any(x => {
        match x {
          Give(other, _) | Clear(other) => other.to_key() == k.to_key()
          Sort(_) => false
        }
      })
    let (key, v) = (k.to_key(), g.to_values())
    if !later &&
      server
      .query(
        "SELECT 1 FROM scores WHERE judge_id = 1 AND heat_id IS ? AND slot IS ? AND person_id IS ? AND value IS ? AND comments IS ?",
        [
          @db.opt_int(key.heat_id),
          @db.opt_int(key.slot),
          @db.opt_int(key.person_id),
          @db.opt_text(v.value),
          @db.opt_text(v.comments),
        ],
      )
      .is_empty() {
      return false
    }
  }
  true
}
