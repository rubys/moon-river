// An event to judge: a copy of a real one, with a judge and heats of our own: a closed heat, two solos under
// one number, and a final, by the first four entries with a back number.
import { execFileSync } from "node:child_process";
import { copyFileSync } from "node:fs";

export const JUDGE = 900001;
export const testEvent = (database, file) => {
  copyFileSync(database, file);
  const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 3000", file, query]).toString().trim();
  const now = "'2026-01-01 00:00:00', '2026-01-01 00:00:00'";
  const four = sql("SELECT e.id FROM entries e JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE l.back IS NOT NULL AND f.id <> 0 GROUP BY l.back ORDER BY l.back LIMIT 4").split("\n");
  if (four.length < 4) { throw Error("needs four couples"); }
  sql(`UPDATE events SET closed_scoring = '1', open_scoring = '1', multi_scoring = '1', solo_scoring = '4', assign_judges = 0, judge_comments = 0, student_judge_assignments = 0, heat_range_cat = 0, ballrooms = 1;
    UPDATE dances SET "order" = "order"; INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (900001, 'Judge, Test', 'Judge', 0, ${now});
    INSERT INTO dances (id, name, "order", heat_length, semi_finals, created_at, updated_at) VALUES (900001, 'Test Waltz', 90001, NULL, 0, ${now}), (900002, 'Test Final', 90002, 2, 1, ${now});`);
  let id = 900000;
  const heat = (number, category, dance, entry) => { id++; sql(`INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (${id}, ${number}, '${category}', ${dance}, ${entry}, ${now})`); return id; };
  const closed = four.map(e => heat(9001, "Closed", 900001, e));
  const solos = four.slice(0, 2).map(e => { const h = heat(9002, "Solo", 900001, e); sql(`INSERT INTO solos (heat_id, "order", created_at, updated_at) VALUES (${h}, ${h}, ${now})`); return h; });
  const final = four.map(e => heat(9003, "Multi", 900002, e));

  return { sql, closed, solos, final };
};
